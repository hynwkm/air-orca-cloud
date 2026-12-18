"""Initialize Aurora from packaged SQL; never accept SQL or credentials in events."""

import ipaddress
import json
import os
import time
from pathlib import Path

import boto3
import pymysql
import sqlparse
from botocore.config import Config

ROOT = Path(__file__).resolve().parent
USERS = ("orca_read", "orca_write", "orca_repl", "orca_staff")
TABLES = {
    "flight",
    "flight_seat",
    "reservation",
    "reservation_item",
    "operation_log",
    "replication_heartbeat",
    "booking_request",
    "seat_hold",
}
_secrets_client = None


def secrets_client():
    global _secrets_client
    if _secrets_client is None:
        _secrets_client = boto3.client(
            "secretsmanager",
            config=Config(
                connect_timeout=5,
                read_timeout=10,
                retries={"mode": "standard", "total_max_attempts": 3},
            ),
        )
    return _secrets_client


def read_secret(arn, expected_user):
    # Fetch AWSCURRENT on every invocation, including warm invocations.
    value = json.loads(secrets_client().get_secret_value(SecretId=arn)["SecretString"])
    if (
        value.get("username") != expected_user
        or not isinstance(value.get("password"), str)
        or not value["password"]
    ):
        raise ValueError("Invalid database secret")
    return value


def statements(path):
    # Splitting on ';' alone corrupts SQL comments and quoted strings.
    text = sqlparse.format(path.read_text(encoding="utf-8"), strip_comments=True)
    return [sql for sql in sqlparse.split(text) if sql.strip().strip(";")]


def check_time(context):
    if context.get_remaining_time_in_millis() < 20000:
        raise TimeoutError("Insufficient time; initialization can be retried")


def connect(admin, context):
    for attempt in range(8):
        check_time(context)
        try:
            return pymysql.connect(
                host=os.environ["DB_HOST"],
                port=3306,
                database="airline",
                user=admin["username"],
                password=admin["password"],
                charset="utf8mb4",
                autocommit=True,
                # Allow the 30-day flight/seat seed INSERT to finish.
                connect_timeout=5,
                read_timeout=60,
                write_timeout=10,
                ssl_ca=str(ROOT / "rds-global-bundle.pem"),
                ssl_verify_cert=True,
                ssl_verify_identity=True,
            )
        except pymysql.err.OperationalError as exc:
            # Readiness/network failures only; never retry access denied or SQL errors.
            if exc.args[0] not in {2002, 2003, 2006, 2013} or attempt == 7:
                raise
            time.sleep(min(2**attempt, 5))
    raise RuntimeError("Database connection unavailable")


def initialize_schema(cursor, context):
    # Existing schema uses IF NOT EXISTS: safe to retry partial MySQL DDL.
    # This is bootstrap only; later schema alterations need a separate migration.
    for sql in statements(ROOT / "schema.sql"):
        check_time(context)
        cursor.execute(sql)
    cursor.execute(
        "SELECT table_name FROM information_schema.tables WHERE table_schema = %s",
        ("airline",),
    )
    if not TABLES.issubset({row[0] for row in cursor.fetchall()}):
        raise ValueError("Required application tables are missing")


def validate_existing_accounts(cursor, replication_host):
    # Refuse to silently leave a broader user@host entry or inherited role behind.
    # Changing replication_host requires deliberate retirement of the old account.
    for user in USERS:
        expected_host = replication_host if user == "orca_repl" else "%"
        cursor.execute("SELECT Host FROM mysql.user WHERE User = %s", (user,))
        if any(row[0] != expected_host for row in cursor.fetchall()):
            raise ValueError(
                "Unexpected account host; review existing service accounts"
            )
        cursor.execute(
            "SELECT FROM_USER FROM mysql.role_edges "
            "WHERE TO_USER = %s AND TO_HOST = %s",
            (user, expected_host),
        )
        if cursor.fetchall():
            raise ValueError("Service accounts must not have inherited roles")


def configure_users(cursor, accounts, replication_host, context):
    # Fixed account names and a validated IPv4 address; all values are bound by driver.
    for user in USERS:
        check_time(context)
        host = replication_host if user == "orca_repl" else "%"
        cursor.execute(
            "CREATE USER IF NOT EXISTS %s@%s IDENTIFIED WITH caching_sha2_password "
            "BY %s REQUIRE SSL",
            (user, host, accounts[user]["password"]),
        )
        cursor.execute(
            "ALTER USER %s@%s IDENTIFIED WITH caching_sha2_password "
            "BY %s REQUIRE SSL",
            (user, host, accounts[user]["password"]),
        )
        # These four service accounts are owned by this initializer. Remove stale
        # direct privileges before applying the reviewed policy. Do not assign roles.
        cursor.execute("REVOKE ALL PRIVILEGES, GRANT OPTION FROM %s@%s", (user, host))
        for sql in statements(ROOT / "grants" / f"{user}.sql"):
            check_time(context)
            if user == "orca_repl":
                cursor.execute(sql, (replication_host,))
            else:
                cursor.execute(sql)


def initialize(context):
    replication_host = str(ipaddress.IPv4Address(os.environ["REPLICATION_HOST"]))
    arns = json.loads(os.environ["ACCOUNT_SECRET_ARNS"])
    if set(arns) != set(USERS):
        raise ValueError("Exactly four account secrets are required")
    # Validate every secret before any DB mutation.
    admin = read_secret(os.environ["ADMIN_SECRET_ARN"], "orcaadmin")
    accounts = {user: read_secret(arns[user], user) for user in USERS}
    with connect(admin, context) as connection:
        with connection.cursor() as cursor:
            cursor.execute("SELECT GET_LOCK('air-orca-db-init', 5)")
            lock_result = cursor.fetchone()
            if lock_result is None or lock_result[0] != 1:
                raise RuntimeError("Another database initializer is running")
            # Closing the connection releases GET_LOCK even on failure.
            validate_existing_accounts(cursor, replication_host)
            initialize_schema(cursor, context)
            for sql in statements(ROOT / "seed.sql"):
                check_time(context)
                cursor.execute(sql)
            configure_users(cursor, accounts, replication_host, context)
    # No SQL, passwords, or secret payloads in logs or Terraform result/state.
    return {"status": "ok", "users": list(USERS)}


def lambda_handler(event, context):
    try:
        if event != {"operation": "initialize"}:
            raise ValueError("Only the initialize operation is supported")
        return initialize(context)
    except Exception as exc:
        # SQL errors can contain statement fragments, including password literals.
        # A raised exception (rather than statusCode:500) fails Terraform invocation.
        code = exc.args[0] if isinstance(exc, pymysql.err.MySQLError) else None
        suffix = f", mysql_code={code}" if isinstance(code, int) else ""
        raise RuntimeError(
            f"DB initialization failed: {type(exc).__name__}{suffix}"
        ) from None
