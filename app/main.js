/* eslint-env browser */
"use strict";
const REDIRECT_URI = new URL("/", location.href).href;
let CONFIG;

async function loadConfig() {
  const response = await fetch("./config.json", {
    cache: "no-store",
    signal: AbortSignal.timeout(8000),
  });
  if (!response.ok) throw Error("config.json HTTP " + response.status);
  const config = await response.json();
  if (
    ![config.domain, config.clientId, config.issuer].every(
      (value) => typeof value === "string" && value.trim(),
    ) ||
    !Array.isArray(config.callbacks) ||
    !config.callbacks.includes(REDIRECT_URI) ||
    config.demo === true ||
    config.apiEnabled !== true
  ) {
    throw Error("config.json의 인증 정보와 API 설정을 확인하세요.");
  }
  return config;
}

const TX = "whale.oauth.tx.v2";
const SESSION = "whale.oauth.session.v2";
const $ = (id) => document.getElementById(id);
let identity = null;
let expiryTimer;
let pending = false;
let jwksPromise;

// 팀에서 지정한 세 개 노선만 사용한다. 역방향도 같은 기종과 좌석 수를 적용한다.
const airports = {
  GMP: "김포",
  ICN: "인천",
  CJU: "제주",
  NRT: "도쿄(나리타)",
  KIX: "오사카(간사이)",
};

const routes = [
  { from: "GMP", to: "CJU", model: "737-8 7E", seats: 189 },
  { from: "ICN", to: "NRT", model: "737-8 7B", seats: 174 },
  { from: "ICN", to: "KIX", model: "737-8 7E", seats: 189 },
];

function findRoute(a, b) {
  return routes.find(
    (r) => (r.from === a && r.to === b) || (r.from === b && r.to === a),
  );
}

function airportLabel(code) {
  return airports[code] + " (" + code + ")";
}

function fillOptions(id, codes, preferred) {
  const el = $(id);
  el.replaceChildren(
    ...codes.map((code) => new Option(airportLabel(code), code)),
  );
  if (codes.includes(preferred)) el.value = preferred;
}

function syncRoute(fromId, toId, preferred) {
  const a = $(fromId).value;
  const allowed = routes
    .filter((r) => r.from === a || r.to === a)
    .map((r) => (r.from === a ? r.to : r.from));
  fillOptions(toId, allowed, preferred);
}

function refreshRouteHint() {
  const r = findRoute($("from").value, $("to").value);
  $("route-hint").textContent = r
    ? "선택 노선: " +
      airportLabel($("from").value) +
      " ↔ " +
      airportLabel($("to").value) +
      " · 운항 기종 " +
      r.model +
      " · 전체 " +
      r.seats +
      "석"
    : "";
}

for (const [a, b] of [
  ["from", "to"],
  ["schedule-from", "schedule-to"],
]) {
  fillOptions(a, Object.keys(airports), "GMP");
  syncRoute(a, b, "CJU");
  $(a).addEventListener("change", () => {
    syncRoute(a, b, $(b).value);
    refreshRouteHint();
  });
  $(b).addEventListener("change", refreshRouteHint);
}

refreshRouteHint();

function day(d) {
  return (
    d.getFullYear() +
    "-" +
    String(d.getMonth() + 1).padStart(2, "0") +
    "-" +
    String(d.getDate()).padStart(2, "0")
  );
}

const today = new Date();
const tomorrow = new Date(today);
tomorrow.setDate(today.getDate() + 1);
const after = new Date(tomorrow);
after.setDate(tomorrow.getDate() + 2);

$("depart").min = day(today);
$("depart").value = day(tomorrow);
$("return-date").min = day(tomorrow);
$("return-date").value = day(after);

$("depart").addEventListener("change", () => {
  $("return-date").min = $("depart").value;
  if ($("return-date").value < $("depart").value) {
    $("return-date").value = $("depart").value;
  }
});

for (const r of document.querySelectorAll("[name=trip]")) {
  r.addEventListener("change", () => {
    const one = document.querySelector("[name=trip]:checked").value === "one";
    $("return-field").hidden = one;
    $("return-date").disabled = one;
    $("return-date").required = !one;
  });
}

$("swap").onclick = () => {
  const a = $("from").value;
  $("from").value = $("to").value;
  syncRoute("from", "to", a);
  refreshRouteHint();
  hideSeats();
};

function tab(name, bookingNumber = "") {
  if (paymentBusy) return;
  for (const n of ["flight", "lookup", "schedule"]) {
    $(n).hidden = n !== name;
    $(n + "-tab").setAttribute("aria-selected", String(n === name));
  }
  $("result").hidden = true;
  hideSeats();
  if (name === "lookup" && active()) {
    $("booking-number").value = bookingNumber;
    reservationNotice("");
    loadReservations();
  }
}

for (const b of document.querySelectorAll("[data-tab]")) {
  b.addEventListener("click", () => tab(b.dataset.tab));
}

function result(text, error = false) {
  const el = $("result");
  el.hidden = false;
  el.textContent = text;
  el.classList.toggle("error", error);
}

// 검색 결과, 편별 좌석, 결제 요청을 분리한다. 실제 배포에서는 서버의 응답만 신뢰한다.
const DRAFT = "whale.search.draft.v3";
const ATTEMPT = "whale.payment.attempt.v3";
const RESERVATION = "whale.reservation.v1";

let reservationAttempt = null;
let seatState = null;
let searchState = null;
let paymentBusy = false;
let searchEpoch = 0;
let pendingAttempt = null;

const money = (n) => Number(n).toLocaleString("ko-KR") + "원";
const active = () => !!identity && identity.exp * 1000 > Date.now();

function hideSeats() {
  searchEpoch++;
  searchState = null;
  seatState = null;
  pendingAttempt = null;
  $("payment-dialog").close();
  $("passenger-fields").replaceChildren();
  $("payment-summary").replaceChildren();
  $("flight-results").hidden = true;
  $("seat-panel").hidden = true;
  $("seat-message").textContent = "";
  $("payment-result").hidden = true;
}

$("flight-form").addEventListener("change", () => {
  if (!paymentBusy) hideSeats();
});

function seatCodes(r) {
  return Array.from(
    { length: r.seats },
    (_, i) => String(Math.floor(i / 6) + 1) + "ABCDEF"[i % 6],
  );
}

async function api(path, method = "GET", body, auth = false, signal) {
  if (!CONFIG) throw Error("서비스 설정을 확인하세요.");
  const headers = { Accept: "application/json" };
  if (auth) {
    if (!active()) throw Error("로그인이 필요합니다.");
    const saved = JSON.parse(sessionStorage.getItem(SESSION) || "{}");
    if (!saved.idToken) throw Error("인증 토큰이 없습니다.");
    headers.Authorization = "Bearer " + saved.idToken;
  }
  if (body) headers["Content-Type"] = "application/json";
  const res = await fetch("/api" + path, {
    method,
    headers,
    signal,
    body: body ? JSON.stringify(body) : undefined,
    cache: "no-store",
    credentials: "omit",
  });
  if (!res.ok) {
    const body = await res.json().catch(() => null);
    const error = Error(
      "API 요청 실패 (" + res.status + "). 다시 확인해 주세요.",
    );
    error.status = res.status;
    error.code = body?.error?.code;
    error.detail = body?.error?.message;
    throw error;
  }
  return { status: res.status, data: await res.json() };
}

async function flights(q) {
  const params = new URLSearchParams({
    origin_code: q.from,
    destination_code: q.to,
    departure_date: q.date,
  });
  return (await api("/flights?" + params)).data.flights;
}

async function seats(f) {
  const path = "/flights/" + encodeURIComponent(f.id) + "/seats";
  return (await api(path, "GET", undefined, true)).data.seats;
}

function getQuery() {
  return {
    from: $("from").value,
    to: $("to").value,
    date: $("depart").value,
    returnDate: $("return-date").disabled ? "" : $("return-date").value,
    count: Number($("passengers").value),
  };
}

function validQuery(q) {
  return (
    !!findRoute(q.from, q.to) &&
    !!q.date &&
    q.date >= day(new Date()) &&
    (!q.returnDate || q.returnDate >= q.date) &&
    Number.isInteger(q.count) &&
    q.count >= 1 &&
    q.count <= 5
  );
}

async function search(q) {
  hideSeats();
  const epoch = searchEpoch;
  if (!validQuery(q)) {
    return result(
      "노선·날짜·인원을 확인하세요. 돌아오는 날은 출발일보다 빠를 수 없습니다.",
      true,
    );
  }
  result("항공편을 조회하고 있습니다.");
  try {
    const queries = [{ from: q.from, to: q.to, date: q.date }];
    if (q.returnDate) {
      queries.push({ from: q.to, to: q.from, date: q.returnDate });
    }
    const groups = await Promise.all(queries.map(flights));
    if (epoch !== searchEpoch) return;
    searchState = {
      q,
      groups,
      picks: groups.map(
        (g) => g.find((f) => f.available >= q.count && f.fare != null) || null,
      ),
    };
    renderFlights();
    result("운항편 조회 결과입니다.");
    $("flight-results").scrollIntoView({ behavior: "smooth", block: "start" });
  } catch (e) {
    if (epoch === searchEpoch) result(e.message, true);
  }
}

function renderFlights() {
  const st = searchState;
  const el = $("flight-cards");
  el.replaceChildren();
  st.groups.forEach((g, i) => {
    const h = document.createElement("h3");
    h.textContent = i ? "오는 편" : "가는 편";
    el.append(h);
    if (!g.length) {
      const p = document.createElement("p");
      p.textContent = "조회된 항공편이 없습니다.";
      el.append(p);
    }
    for (const f of g) {
      const ok = f.available >= st.q.count && f.fare != null;
      const l = document.createElement("label");
      l.className = "flight-card" + (ok ? "" : " sold");
      const input = document.createElement("input");
      input.type = "radio";
      input.name = "leg" + i;
      input.disabled = !ok;
      input.checked = st.picks[i]?.id === f.id;
      input.onchange = () => {
        st.picks[i] = f;
        seatState = null;
        $("seat-panel").hidden = true;
        updateStart();
      };
      const info = document.createElement("div");
      info.className = "details";
      const title = document.createElement("strong");
      title.textContent =
        f.number + " · " + airportLabel(f.from) + " → " + airportLabel(f.to);
      const small = document.createElement("small");
      small.textContent =
        f.date +
        " · " +
        f.departure +
        " → " +
        f.arrival +
        " · " +
        f.model +
        " / " +
        f.capacity +
        "석";
      const inv = document.createElement("small");
      inv.textContent =
        "잔여 " +
        f.available +
        "석" +
        (ok ? "" : f.available === 0 ? " · 매진" : " · 인원보다 잔여석 부족");
      info.append(title, small, inv);
      const price = document.createElement("strong");
      price.textContent =
        f.available === 0
          ? "매진"
          : f.fare == null
            ? "운임 확인 불가"
            : money(f.fare) + " / 1인";
      l.append(input, info, price);
      el.append(l);
      const layout = document.createElement("button");
      layout.type = "button";
      layout.className = "secondary-btn";
      layout.textContent = "좌석 배치 보기 · " + f.capacity + "석";
      layout.onclick = () => showLayout(f);
      el.append(layout);
    }
  });
  $("flight-results").hidden = false;
  updateStart();
}

function updateStart() {
  const ok = searchState.picks.every(Boolean);
  $("start-seats").disabled = !ok;
  $("start-hint").textContent = ok
    ? active()
      ? "항공편을 확인한 뒤 좌석을 선택하세요."
      : "좌석 선택 시 로그인합니다. 로그인 후 예약창으로 돌아옵니다."
    : "매진 또는 잔여석 부족입니다. 좌석 배치 보기로 기종별 좌석을 확인할 수 있습니다.";
}

$("flight-form").onsubmit = (e) => {
  e.preventDefault();
  if (!paymentBusy) search(getQuery());
};

$("start-seats").onclick = async () => {
  if (!searchState || paymentBusy || !searchState.picks.every(Boolean)) return;
  if (!active()) {
    sessionStorage.setItem(
      DRAFT,
      JSON.stringify({
        q: searchState.q,
        ids: searchState.picks.map((f) => f.id),
      }),
    );
    await action(() => authorize(false));
    return;
  }
  await beginSeats();
};

async function resumeDraft() {
  if (!active()) return;
  const raw = sessionStorage.getItem(DRAFT);
  if (!raw) return;
  sessionStorage.removeItem(DRAFT);
  try {
    const d = JSON.parse(raw);
    const q = d.q;
    if (!validQuery(q)) return;
    tab("flight");
    $("from").value = q.from;
    syncRoute("from", "to", q.to);
    refreshRouteHint();
    $("depart").value = q.date;
    $("return-date").min = q.date;
    document.querySelector(
      "[name=trip][value=" + (q.returnDate ? "round" : "one") + "]",
    ).checked = true;
    $("return-field").hidden = !q.returnDate;
    $("return-date").disabled = !q.returnDate;
    $("return-date").required = !!q.returnDate;
    if (q.returnDate) $("return-date").value = q.returnDate;
    $("passengers").value = String(q.count);
    await search(q);
    if (searchState) {
      searchState.picks = searchState.groups.map(
        (g, i) =>
          g.find(
            (f) =>
              f.id === d.ids[i] && f.available >= q.count && f.fare != null,
          ) || null,
      );
      renderFlights();
      if (searchState.picks.every(Boolean)) await beginSeats();
    }
  } catch (e) {
    result("이전 검색을 복원하지 못했습니다. 다시 검색하세요.", true);
  }
}

async function beginSeats() {
  const st = searchState;
  if (!st || !active() || !st.picks.every(Boolean)) return;
  const epoch = searchEpoch;
  $("start-seats").disabled = true;
  try {
    const maps = await Promise.all(st.picks.map(seats));
    if (epoch !== searchEpoch || !active()) return;
    if (
      maps.some(
        (m) => m.filter((x) => x.status === "AVAILABLE").length < st.q.count,
      )
    ) {
      result("잔여석이 부족합니다. 항공편을 다시 검색하세요.", true);
      return;
    }
    seatState = {
      flights: st.picks.slice(),
      maps,
      count: st.q.count,
      leg: 0,
      selected: st.picks.map(() => Array(st.q.count).fill(null)),
    };
    buildPassengerFields(seatState);
    pendingAttempt = null;
    $("seat-panel").hidden = false;
    $("confirm-seats").hidden = false;
    $("payment-result").hidden = true;
    renderSeats();
    $("seat-panel").scrollIntoView({ behavior: "smooth", block: "start" });
  } catch (e) {
    result(e.message, true);
  } finally {
    if (searchState) updateStart();
  }
}

// 전체 기종 배치도는 로그인 및 실제 재고와 무관하게 열람할 수 있다.
function showLayout(f) {
  const map = $("layout-map");
  map.replaceChildren();
  $("layout-meta").textContent =
    airportLabel(f.from) +
    " → " +
    airportLabel(f.to) +
    " · " +
    f.model +
    " · 전체 " +
    f.capacity +
    "석";
  const codes = seatCodes({ seats: f.capacity });
  for (let row = 0; row < Math.ceil(codes.length / 6); row++) {
    const line = document.createElement("div");
    line.className = "seat-row";
    const n = document.createElement("span");
    n.className = "row-number";
    n.textContent = String(row + 1);
    line.append(n);
    for (let col = 0; col < 6; col++) {
      if (col === 3) line.append(document.createElement("span"));
      const code = codes[row * 6 + col];
      const box = document.createElement("span");
      if (code) {
        box.className = "layout-seat";
        box.textContent = code;
      }
      line.append(box);
    }
    map.append(line);
  }
  $("layout-dialog").showModal();
}

$("close-layout").onclick = $("close-layout-bottom").onclick = () =>
  $("layout-dialog").close();

function renderSeats() {
  const st = seatState;
  if (!st) return;
  const f = st.flights[st.leg];
  const selected = st.selected[st.leg];
  const map = $("seat-map");
  $("seat-message").textContent = "";
  $("seat-meta").textContent =
    "노선 " +
    airportLabel(f.from) +
    " ↔ " +
    airportLabel(f.to) +
    " · 항공기 " +
    f.model +
    " · 전체 " +
    f.capacity +
    "석 · 선택 가능 " +
    st.maps[st.leg].filter((x) => x.status === "AVAILABLE").length +
    "석 · 탑승객 " +
    st.count +
    "명";
  $("in-leg").hidden = st.flights.length === 1;
  $("out-leg").setAttribute("aria-selected", String(st.leg === 0));
  $("in-leg").setAttribute("aria-selected", String(st.leg === 1));
  $("seat-route").textContent =
    f.number +
    " · " +
    airportLabel(f.from) +
    " → " +
    airportLabel(f.to) +
    " · " +
    f.date;
  map.replaceChildren();
  const codes = st.maps[st.leg];
  for (let row = 0; row < Math.ceil(codes.length / 6); row++) {
    const line = document.createElement("div");
    line.className = "seat-row";
    const label = document.createElement("span");
    label.className = "row-number";
    label.textContent = String(row + 1);
    line.append(label);
    for (let col = 0; col < 6; col++) {
      if (col === 3) line.append(document.createElement("span"));
      const x = codes[row * 6 + col];
      if (!x) {
        line.append(document.createElement("span"));
        continue;
      }
      const b = document.createElement("button");
      b.type = "button";
      b.className = "seat";
      b.textContent = x.code;
      b.disabled = x.status !== "AVAILABLE";
      b.title =
        x.status === "BLOCKED"
          ? "판매 차단"
          : x.status === "BOOKED"
            ? "확정 좌석"
            : x.status === "HELD"
              ? "결제 대기 중인 좌석"
              : "선택 가능";
      b.setAttribute("aria-pressed", String(selected.includes(x.code)));
      b.onclick = () => {
        if (paymentBusy || pendingAttempt || st.completed) return;
        const current = selected.indexOf(x.code);
        if (current >= 0) selected[current] = null;
        else if (selected.includes(null))
          selected[selected.indexOf(null)] = x.code;
        else {
          $("seat-message").textContent = "탑승객 수만큼만 선택하세요.";
          return;
        }
        pendingAttempt = null;
        b.setAttribute("aria-pressed", String(selected.includes(x.code)));
        $("seat-message").textContent = "";
        updateSeatSummary();
        if (selected.every(Boolean)) {
          const target = $("next-leg").hidden
            ? $("passenger-section")
            : $("next-leg");
          target.scrollIntoView({ block: "nearest", behavior: "smooth" });
        }
      };
      line.append(b);
    }
    map.append(line);
  }
  updateSeatSummary();
}

function buildPassengerFields(st) {
  const fields = $("passenger-fields");
  fields.replaceChildren();
  st.people = Array.from({ length: st.count }, (_, i) => {
    const row = document.createElement("fieldset");
    const title = document.createElement("legend");
    row.append(title);
    function nameField(caption) {
      const label = document.createElement("label");
      label.className = "field";
      const span = document.createElement("span");
      span.textContent = caption;
      const input = document.createElement("input");
      input.required = true;
      input.maxLength = 50;
      input.autocomplete = "off";
      input.oninput = updateSeatSummary;
      label.append(span, input);
      row.append(label);
      return input;
    }
    fields.append(row);
    return {
      passengerRef: i + 1,
      title,
      family: nameField("성"),
      given: nameField("이름"),
    };
  });
}

function readyToPay(st) {
  return (
    st &&
    !st.completed &&
    !paymentBusy &&
    !st.refreshFailed &&
    st.selected.every((leg) => leg.every(Boolean)) &&
    st.people.every(({ family, given }) =>
      [family, given].every(
        (input) => input.value.trim() && input.validity.valid,
      ),
    )
  );
}

function updateSeatSummary() {
  const st = seatState;
  if (!st) return;
  $("seat-summary").textContent = st.selected
    .map(
      (x, i) =>
        (i ? "오는 편 " : "가는 편 ") +
        x.filter(Boolean).length +
        "/" +
        st.count +
        "석 " +
        x.filter(Boolean).join(", "),
    )
    .join(" / ");
  const missing = st.selected.findIndex((leg) => leg.includes(null));
  $("passenger-section").hidden = !!st.completed;
  $("next-leg").hidden = missing < 0 || !st.selected[st.leg].every(Boolean);
  $("next-leg").textContent =
    missing === 1 ? "오는 편 좌석 선택하기" : "가는 편 좌석 선택하기";
  st.people.forEach(({ title, family, given }, i) => {
    title.textContent =
      "승객 " +
      (i + 1) +
      " · " +
      st.selected
        .map((leg, j) => (j ? "오는 편 " : "가는 편 ") + (leg[i] || "미선택"))
        .join(" · ");
    family.disabled = given.disabled =
      paymentBusy || !!pendingAttempt || !!st.completed;
  });
  $("confirm-seats").disabled = !readyToPay(st);
  $("passenger-hint").textContent =
    st.completed || paymentBusy
      ? ""
      : missing >= 0
        ? (missing ? "오는 편" : "가는 편") +
          " 좌석을 " +
          st.selected[missing].filter((seat) => !seat).length +
          "석 더 선택하세요."
        : !readyToPay(st)
          ? "모든 승객의 성과 이름을 입력하세요."
          : "";
}

function switchLeg(i) {
  if (seatState && seatState.flights[i] && !paymentBusy) {
    seatState.leg = i;
    renderSeats();
  }
}

$("out-leg").onclick = () => switchLeg(0);
$("in-leg").onclick = () => switchLeg(1);

$("next-leg").onclick = () => {
  switchLeg(1 - seatState.leg);
  $("seat-leg").scrollIntoView({ block: "start", behavior: "smooth" });
};

function itinerary(st) {
  return st.flights.map((f, i) => ({
    flightId: f.id,
    number: f.number,
    from: f.from,
    to: f.to,
    date: f.date,
    seats: [...st.selected[i]],
    fare: f.fare,
  }));
}

function describe(legs) {
  return legs
    .map((l) => {
      const route = findRoute(l.from, l.to);
      const info = route
        ? " · " + route.model + " · " + route.seats + "석"
        : "";
      return (
        l.number +
        " · " +
        airportLabel(l.from) +
        " → " +
        airportLabel(l.to) +
        info +
        " · " +
        l.date +
        " · 좌석 " +
        l.seats.join(", ")
      );
    })
    .join("\n");
}

// 결제 정보는 문자열 한 덩어리 대신 편별 항목과 총액으로 표시한다.
function renderPaymentSummary(legs, passengers) {
  const el = $("payment-summary");
  el.replaceChildren();
  passengers.forEach(({ passengerRef, familyName, givenName }, i) => {
    const row = document.createElement("div");
    row.className = "pay-person";
    const name = document.createElement("strong");
    name.textContent =
      "승객 " + passengerRef + " · " + familyName + " " + givenName;
    const seats = document.createElement("span");
    seats.textContent = legs
      .map((leg, j) => (j ? "오는 편 " : "가는 편 ") + leg.seats[i])
      .join(" / ");
    row.append(name, seats);
    el.append(row);
  });
  legs.forEach((l, i) => {
    const route = findRoute(l.from, l.to);
    const block = document.createElement("section");
    block.className = "pay-leg";
    const h = document.createElement("h3");
    h.textContent = (i ? "오는 편" : "가는 편") + " · " + l.number;
    const dl = document.createElement("dl");
    for (const [label, value] of [
      ["노선", airportLabel(l.from) + " → " + airportLabel(l.to)],
      ["탑승일", l.date],
      ["기종", route ? route.model : "-"],
      ["전체 좌석", route ? route.seats + "석" : "-"],
      ["선택 좌석", l.seats.join(", ")],
      ["운임", money(l.fare * l.seats.length)],
    ]) {
      const dt = document.createElement("dt");
      const dd = document.createElement("dd");
      dt.textContent = label;
      dd.textContent = value;
      dl.append(dt, dd);
    }
    block.append(h, dl);
    el.append(block);
  });
  const total = document.createElement("div");
  total.className = "pay-total";
  const label = document.createElement("span");
  const amount = document.createElement("strong");
  label.textContent = "총 결제 금액";
  amount.textContent = money(
    legs.reduce((n, l) => n + l.fare * l.seats.length, 0),
  );
  total.append(label, amount);
  el.append(total);
}

let review = null;

function clearBookingAttempt(owner) {
  pendingAttempt = null;
  reservationAttempt = null;
  sessionStorage.removeItem(ATTEMPT + "." + owner);
  sessionStorage.removeItem(RESERVATION + "." + owner);
}

$("confirm-seats").onclick = async () => {
  if (!active() || !readyToPay(seatState)) return;

  const st = seatState;
  const legs = itinerary(st);
  const passengers = st.people.map(({ passengerRef, family, given }) => ({
    passengerRef,
    familyName: family.value.trim(),
    givenName: given.value.trim(),
  }));

  const owner = identity.sub;
  const attemptKey = ATTEMPT + "." + owner;
  let saved = JSON.parse(sessionStorage.getItem(attemptKey) || "null");

  const payload = {
    outcome: "APPROVE",
    passengers,
    legs: legs.map((leg) => ({
      flightId: leg.flightId,
      assignments: passengers.map(({ passengerRef }, i) => ({
        passengerRef,
        seatNo: leg.seats[i],
      })),
    })),
  };

  const signature = b64(
    new Uint8Array(
      await crypto.subtle.digest(
        "SHA-256",
        new TextEncoder().encode(JSON.stringify(payload)),
      ),
    ),
  );

  if (paymentBusy || st !== seatState || identity?.sub !== owner) return;
  paymentBusy = true;
  updateSeatSummary();
  payStatus("예약 요청을 처리하고 있습니다.");

  try {
    if (saved && saved.signature !== signature) {
      const previous =
        reservationAttempt?.requestId === saved.requestId
          ? await reservationResult(reservationAttempt.confirmationToken)
          : null;
      if (identity?.sub !== owner || st !== seatState) return;
      if (!["EXPIRED", "FAILED", "SEAT_CONFLICT"].includes(previous?.status)) {
        throw Error("이전 예약 요청의 결과를 먼저 확인하세요.");
      }
      clearBookingAttempt(owner);
      saved = null;
    }

    pendingAttempt = saved || { signature, requestId: random() };
    sessionStorage.setItem(attemptKey, JSON.stringify(pendingAttempt));
    const savedReservation =
      reservationAttempt?.requestId === pendingAttempt.requestId
        ? reservationAttempt
        : null;

    if (!savedReservation) {
      const response = await realSubmit({
        ...payload,
        requestId: pendingAttempt.requestId,
      });

      reservationAttempt = {
        requestId: pendingAttempt.requestId,
        confirmationToken: response.confirmation_token,
      };
    }

    const holdResult = await waitForHold(reservationAttempt.confirmationToken);
    if (identity?.sub !== owner || st !== seatState) return;

    if (["EXPIRED", "FAILED", "SEAT_CONFLICT"].includes(holdResult.status)) {
      clearBookingAttempt(owner);
    }
    if (holdResult.status !== "PAYMENT_PENDING") {
      throw Error("좌석 확보 실패 또는 예약 만료: " + holdResult.status);
    }

    review = { st, legs, passengers };
    renderPaymentSummary(legs, passengers);

    $("payment-help").textContent =
      "좌석 확보 완료. 테스트 결제를 진행할 수 있습니다.";

    $("payment-checked").checked = false;
    updatePaymentButton();
    $("payment-dialog").showModal();

    payStatus("좌석 확보 완료. 결제를 진행해 주세요.");
  } catch (e) {
    payStatus(e.message, true);
  } finally {
    paymentBusy = false;
    if (seatState) updateSeatSummary();
  }
};

function updatePaymentButton() {
  for (const b of document.querySelectorAll("[data-pay]")) {
    b.disabled = !$("payment-checked").checked || !active();
  }
}

$("payment-checked").onchange = updatePaymentButton;

$("payment-dialog").onclose = () => {
  if ($("payment-dialog").open) return;
  review = null;
  $("payment-summary").replaceChildren();
};

function showReceipt(number, legs) {
  const el = $("payment-result");
  el.replaceChildren();
  el.classList.add("receipt");

  const h = document.createElement("h3");
  h.textContent = "예약이 확정되었습니다";

  const n = document.createElement("div");
  n.className = "receipt-id";
  n.textContent = String(number);

  const p = document.createElement("p");
  p.textContent = describe(legs);

  const total = document.createElement("strong");
  total.textContent =
    "테스트 결제 요청 금액 " +
    money(legs.reduce((sum, l) => sum + l.fare * l.seats.length, 0));

  const actions = document.createElement("div");
  actions.className = "receipt-actions";

  const view = document.createElement("button");
  view.type = "button";
  view.className = "primary";
  view.textContent = "내 예약 확인";
  view.onclick = () => {
    tab("lookup", /^[A-Z0-9]{6}$/.test(String(number)) ? String(number) : "");
    $("booking").scrollIntoView({ behavior: "smooth" });
  };

  const next = document.createElement("button");
  next.type = "button";
  next.className = "secondary-btn";
  next.textContent = "다른 항공권 검색";
  next.onclick = () => {
    tab("flight");
    $("booking").scrollIntoView({ behavior: "smooth" });
  };

  actions.append(view, next);
  el.append(h, n, p, total, actions);
  el.scrollIntoView({ behavior: "smooth", block: "center" });
}

function payStatus(message, error = false) {
  const e = $("payment-result");
  e.hidden = false;
  e.classList.remove("receipt");
  e.textContent = message;
  e.classList.toggle("error", error);
}

const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

async function realSubmit(req) {
  const body = {
    request_id: req.requestId,
    passengers: req.passengers.map(
      ({ passengerRef, familyName, givenName }) => ({
        passenger_ref: passengerRef,
        family_name: familyName,
        given_name: givenName,
      }),
    ),
    legs: req.legs.map(({ flightId, assignments }) => ({
      flight_id: flightId,
      assignments: assignments.map(({ passengerRef, seatNo }) => ({
        passenger_ref: passengerRef,
        seat_no: seatNo,
      })),
    })),
  };

  const res = await api("/reservations", "POST", body, true);

  if (
    res.status !== 202 ||
    !res.data.confirmation_token ||
    res.data.request_id !== req.requestId
  ) {
    throw Error("예약 요청 접수 또는 확인 토큰 발급에 실패했습니다.");
  }

  reservationAttempt = {
    requestId: req.requestId,
    confirmationToken: res.data.confirmation_token,
  };

  sessionStorage.setItem(
    RESERVATION + "." + identity.sub,
    JSON.stringify(reservationAttempt),
  );

  return res.data;
}

async function reservationResult(token, signal) {
  return (
    await api(
      "/payments/result",
      "POST",
      { confirmation_token: token },
      true,
      signal,
    )
  ).data;
}

// 좌석 확보 단계에서는 PAYMENT_PENDING이 확인되면 polling을 종료한다.
async function waitForHold(token) {
  const timeout = 60000;
  const deadline = performance.now() + timeout;
  const signal = AbortSignal.timeout(timeout);
  let seenBooking = false;

  while (performance.now() < deadline && !signal.aborted) {
    try {
      const result = await reservationResult(token, signal);
      seenBooking = true;
      if (
        [
          "PAYMENT_PENDING",
          "CONFIRMED",
          "SEAT_CONFLICT",
          "FAILED",
          "EXPIRED",
        ].includes(result.status)
      ) {
        return result;
      }
    } catch (error) {
      if (signal.aborted) break;
      // 첫 커밋 전에는 요청이 보이지 않을 수 있다. 경로 오류도 NOT_FOUND를 사용한다.
      if (
        seenBooking ||
        error.status !== 404 ||
        error.code !== "NOT_FOUND" ||
        error.detail === "요청한 경로를 찾을 수 없습니다."
      ) {
        throw error;
      }
    }

    const remaining = deadline - performance.now();
    if (remaining > 0) await sleep(Math.min(1500, remaining));
  }

  throw Error("좌석 확보 결과 확인 시간이 초과되었습니다.");
}

// 결제 승인 이후에는 PAYMENT_PENDING 상태를 유지하며 최종 결과를 기다린다.
async function waitForFinalReservation(token) {
  const deadline = Date.now() + 60000;

  while (Date.now() < deadline) {
    const result = await reservationResult(token);

    if (
      ["CONFIRMED", "SEAT_CONFLICT", "FAILED", "EXPIRED"].includes(
        result.status,
      )
    ) {
      return result;
    }

    await sleep(1500);
  }

  throw Error("예약 확정 결과 확인 시간이 초과되었습니다.");
}

async function submitPayment(outcome) {
  if (outcome !== "APPROVE") return;
  if (
    !active() ||
    !readyToPay(seatState) ||
    review?.st !== seatState ||
    !$("payment-checked").checked ||
    !$("payment-dialog").open
  )
    return;

  const st = seatState;
  const owner = identity.sub;
  const snapshot = review;
  const { legs, passengers } = snapshot;

  const payload = {
    outcome,
    passengers,
    legs: legs.map((leg) => ({
      flightId: leg.flightId,
      assignments: passengers.map(({ passengerRef }, i) => ({
        passengerRef,
        seatNo: leg.seats[i],
      })),
    })),
  };

  // 재시도에는 요청 ID와 해시만 저장하고 승객 이름은 저장하지 않는다.
  const signature = b64(
    new Uint8Array(
      await crypto.subtle.digest(
        "SHA-256",
        new TextEncoder().encode(JSON.stringify(payload)),
      ),
    ),
  );

  if (
    paymentBusy ||
    review !== snapshot ||
    seatState !== st ||
    !active() ||
    identity.sub !== owner ||
    !$("payment-dialog").open ||
    !$("payment-checked").checked
  )
    return;

  if (pendingAttempt && pendingAttempt.signature !== signature) {
    payStatus("이전 결제의 최종 결과를 먼저 확인하세요.", true);
    $("payment-dialog").close();
    return;
  }

  const attemptKey = ATTEMPT + "." + owner;
  const saved = JSON.parse(sessionStorage.getItem(attemptKey) || "null");

  if (saved && saved.signature !== signature) {
    payStatus(
      "이전 결제의 결과가 확인되지 않았습니다. 동일한 여정과 승객 이름, 좌석 배정으로 다시 시도하세요.",
      true,
    );
    $("payment-dialog").close();
    return;
  }

  if (!pendingAttempt) {
    pendingAttempt = saved || { signature, requestId: random() };
  }

  if (!reservationAttempt?.confirmationToken) {
    payStatus(
      "예약 확인 토큰이 없습니다. 좌석 확보부터 다시 진행해 주세요.",
      true,
    );
    $("payment-dialog").close();
    return;
  }

  sessionStorage.setItem(attemptKey, JSON.stringify(pendingAttempt));

  const req = { ...payload, requestId: pendingAttempt.requestId };
  $("payment-dialog").close();
  paymentBusy = true;
  updateSeatSummary();
  payStatus("처리 중 · 서버 확정 결과를 기다립니다.");

  try {
    const response = await api(
      "/payments",
      "POST",
      {
        request_id: req.requestId,
        confirmation_token: reservationAttempt.confirmationToken,
        outcome: "APPROVE",
      },
      true,
    );

    if (response.status !== 202 && response.status !== 200) {
      throw Error("결제 승인 요청을 접수하지 못했습니다.");
    }

    const r =
      response.status === 200
        ? response.data
        : await waitForFinalReservation(reservationAttempt.confirmationToken);

    if (!active() || identity.sub !== owner) return;

    if (r.status === "CONFIRMED" && !r.pnr) {
      throw Error("예약번호가 누락되었습니다.");
    }

    if (
      !["CONFIRMED", "FAILED", "SEAT_CONFLICT", "EXPIRED"].includes(r.status)
    ) {
      throw Error("확정 결과를 확인하지 못했습니다.");
    }
    clearBookingAttempt(owner);

    if (r.status === "CONFIRMED") {
      payStatus("예약 확정 · 예약번호 " + r.pnr + "\n" + describe(legs));

      st.completed = true;
      for (const { family, given } of st.people) {
        family.value = "";
        given.value = "";
      }

      $("confirm-seats").hidden = true;
      showReceipt(r.pnr, legs);
    } else if (r.status === "FAILED") {
      payStatus(
        "예약 처리에 실패했습니다. 최신 좌석 상태를 확인하고 있습니다.",
        true,
      );

      try {
        const maps = await Promise.all(st.flights.map(seats));

        if (seatState !== st || !active() || identity.sub !== owner) return;

        st.maps = maps;
        st.refreshFailed = false;

        // 기존 좌석 중 현재 선택 가능한 좌석만 유지
        st.selected = st.selected.map((leg, i) =>
          leg.map((code) =>
            maps[i].some(
              (seat) => seat.code === code && seat.status === "AVAILABLE",
            )
              ? code
              : null,
          ),
        );

        renderSeats();

        const needsReselection = st.selected.some((leg) => leg.includes(null));

        payStatus(
          needsReselection
            ? "예약에 실패했습니다. 선택할 수 없는 좌석을 다시 선택해 주세요."
            : "예약에 실패했습니다. 기존 좌석과 승객 정보가 유지됩니다. 다시 시도해 주세요.",
          true,
        );
      } catch {
        if (seatState !== st) return;

        st.refreshFailed = true;

        payStatus(
          "좌석 정보를 불러오지 못했습니다. 항공편을 다시 검색해 주세요.",
          true,
        );
      }
    } else if (r.status === "SEAT_CONFLICT") {
      payStatus(
        "결제 처리 중 좌석 충돌이 발생했습니다. 좌석을 다시 선택하세요.",
        true,
      );

      st.maps = await Promise.all(st.flights.map(seats));
      st.selected = st.flights.map(() => Array(st.count).fill(null));
      renderSeats();
    } else if (r.status === "EXPIRED") {
      payStatus(
        "좌석 확보 시간이 만료되었습니다. 좌석을 다시 확인하고 예약을 진행해 주세요.",
        true,
      );
    } else {
      throw Error("확정 결과를 확인하지 못했습니다.");
    }
  } catch (e) {
    payStatus(
      e.message + " 같은 여정·좌석에서 결제하기를 다시 눌러 주세요.",
      true,
    );
  } finally {
    paymentBusy = false;
    if (seatState) updateSeatSummary();
  }
}

for (const b of document.querySelectorAll("[data-pay]")) {
  b.onclick = () => submitPayment(b.dataset.pay);
}

// 본인 예약 목록 및 상세는 서버에서 인증 주체로 제한해야 한다.
function reservationNotice(message, error = false) {
  const el = $("reservation-notice");
  el.hidden = !message;
  el.textContent = message;
  el.classList.toggle("error", error);
}

async function loadReservations() {
  if (!active()) return;

  const owner = identity.sub;
  const el = $("reservations");
  el.replaceChildren();

  try {
    const response = await api("/reservations", "GET", undefined, true);
    const list = response.data.reservations || [];

    if (!active() || identity.sub !== owner) return;

    const filter = $("booking-number").value.trim().toUpperCase();
    const rows = list.filter(
      (r) => !filter || String(r.pnr).toUpperCase() === filter,
    );

    if (!rows.length) {
      el.textContent = "조회 가능한 본인 예약이 없습니다.";
      return;
    }

    for (const r of rows) {
      const item = document.createElement("details");
      item.className = "reservation-card";
      item.open = true;

      const summary = document.createElement("summary");
      const statusLabel = {
        CONFIRMED: "예약 확정",
        CANCELLED: "예약 취소 완료",
      };

      summary.textContent =
        "예약번호 " + r.pnr + " · " + (statusLabel[r.status] || r.status);

      const detail = document.createElement("p");
      detail.textContent = describe(r.legs);
      item.append(summary, detail);

      if (r.status === "CONFIRMED") {
        const tools = document.createElement("div");
        tools.className = "reservation-tools";

        const button = document.createElement("button");
        button.type = "button";
        button.className = "cancel-booking";
        button.textContent = "예약 취소";
        button.disabled = true;

        const note = document.createElement("small");
        note.textContent = "취소 API 연동 후 이용 가능합니다.";

        tools.append(button, note);
        item.append(tools);
      }

      el.append(item);
    }
  } catch (e) {
    if (active() && identity.sub === owner) el.textContent = e.message;
  }
}

$("lookup-form").onsubmit = async (e) => {
  e.preventDefault();
  if (!active()) {
    await action(() => authorize(false));
    return;
  }
  reservationNotice("");
  await loadReservations();
};

$("schedule-form").onsubmit = (e) => {
  e.preventDefault();
  const a = $("schedule-from").value;
  const b = $("schedule-to").value;
  const r = findRoute(a, b);
  if (!r) return result("운항하지 않는 노선입니다.", true);
  result(
    airportLabel(a) +
      " → " +
      airportLabel(b) +
      " | " +
      r.model +
      " · 전체 " +
      r.seats +
      "석. " +
      "실시간 운항편은 항공권 예매에서 조회하세요.",
  );
};

for (const b of document.querySelectorAll("[data-dest]")) {
  b.onclick = () => {
    tab("flight");
    const route = routes.find((r) => r.to === b.dataset.dest);
    if (!route) return;
    $("from").value = route.from;
    syncRoute("from", "to", route.to);
    refreshRouteHint();
    $("booking").scrollIntoView({ behavior: "smooth" });
  };
}

for (const b of document.querySelectorAll("[data-action]")) {
  b.onclick = () => {
    const a = b.dataset.action;
    if (a === "lookup") {
      tab("lookup");
      $("booking").scrollIntoView({ behavior: "smooth" });
    } else if (a === "member") {
      $("auth").scrollIntoView({ behavior: "smooth" });
    } else {
      const el = $("service-notice");
      el.hidden = false;
      el.textContent =
        a === "checkin"
          ? "온라인 체크인은 예약 API 연동 이후 제공됩니다."
          : "수하물 허용량과 요금은 실제 운임 정책 연동 이후 제공됩니다.";
    }
  };
}

function authStatus(message, error = false) {
  $("auth-status").textContent = message;
  $("auth-status").style.color = error ? "#a12e2e" : "";
}

function renderAuth() {
  const isActive = !!identity && identity.exp * 1000 > Date.now();
  $("auth-main").textContent = isActive ? "로그아웃" : "로그인";
  $("signup").hidden = isActive;
  $("auth-sep").hidden = isActive;
  $("greeting").hidden = !isActive;
  $("greeting").textContent = isActive ? "회원님 환영합니다" : "";
  $("account").textContent = isActive
    ? identity.email || identity["cognito:username"] || "회원"
    : "";

  if (isActive) {
    authStatus("로그인되었습니다.");
  } else {
    authStatus("로그인 후 회원 서비스를 이용할 수 있습니다.");
  }
}
function setIdentity(claims) {
  identity = claims;
  clearTimeout(expiryTimer);

  reservationAttempt = claims
    ? JSON.parse(
        sessionStorage.getItem(RESERVATION + "." + claims.sub) || "null",
      )
    : null;

  renderAuth();

  if (claims) {
    expiryTimer = setTimeout(
      () => {
        clearSession();
        authStatus("로그인이 만료되었습니다. 다시 로그인하세요.");
      },
      Math.max(0, Math.min(2147483647, claims.exp * 1000 - Date.now())),
    );
  }
}

function clearSession() {
  sessionStorage.removeItem(SESSION);
  sessionStorage.removeItem(TX);
  sessionStorage.removeItem(DRAFT);
  setIdentity(null);
  hideSeats();
  $("reservations").replaceChildren();
  reservationNotice("");
}

function b64(bytes) {
  return btoa(String.fromCharCode(...bytes))
    .replace(/\+/g, "-")
    .replace(/\//g, "_")
    .replace(/=+$/, "");
}

function unb64(s) {
  const v = s.replace(/-/g, "+").replace(/_/g, "/");
  return Uint8Array.from(
    atob(v.padEnd(Math.ceil(v.length / 4) * 4, "=")),
    (c) => c.charCodeAt(0),
  );
}

function random() {
  return b64(crypto.getRandomValues(new Uint8Array(32)));
}

function domain() {
  const raw = String(CONFIG.domain).trim().replace(/\/+$/, "");
  const u = new URL(raw.includes("://") ? raw : "https://" + raw);

  if (
    u.protocol !== "https:" ||
    u.username ||
    u.password ||
    u.pathname !== "/" ||
    u.search ||
    u.hash
  ) {
    throw Error("Cognito 도메인 설정을 확인하세요.");
  }

  return u.origin;
}

function decodePart(v) {
  return JSON.parse(new TextDecoder().decode(unb64(v)));
}

async function verifyID(token, nonce) {
  const parts = token.split(".");
  if (parts.length !== 3) throw Error("ID 토큰 형식 오류");

  const h = decodePart(parts[0]);
  const c = decodePart(parts[1]);

  if (
    h.alg !== "RS256" ||
    c.iss !== CONFIG.issuer ||
    c.aud !== CONFIG.clientId ||
    c.token_use !== "id" ||
    !Number.isFinite(c.exp) ||
    c.exp * 1000 <= Date.now() ||
    !nonce ||
    c.nonce !== nonce
  ) {
    throw Error("ID 토큰 검증에 실패했습니다.");
  }

  if (!jwksPromise) {
    jwksPromise = fetch(
      CONFIG.issuer.replace(/\/+$/, "") + "/.well-known/jwks.json",
      { credentials: "omit" },
    )
      .then((r) => {
        if (!r.ok) throw Error("인증 공개키 조회 실패");
        return r.json();
      })
      .catch((e) => {
        jwksPromise = null;
        throw e;
      });
  }

  const keys = await jwksPromise;
  const jwk = keys.keys.find((k) => k.kid === h.kid && k.kty === "RSA");

  if (!jwk) {
    jwksPromise = null;
    throw Error("인증 공개키가 변경되었습니다. 다시 로그인하세요.");
  }

  const key = await crypto.subtle.importKey(
    "jwk",
    jwk,
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
    false,
    ["verify"],
  );

  const valid = await crypto.subtle.verify(
    "RSASSA-PKCS1-v1_5",
    key,
    unb64(parts[2]),
    new TextEncoder().encode(parts[0] + "." + parts[1]),
  );

  if (!valid) throw Error("ID 토큰 서명 검증 실패");
  return c;
}

async function authorize(signup) {
  if (!CONFIG.domain || !CONFIG.clientId || !CONFIG.issuer) {
    throw Error("로그인 설정을 불러오지 못했습니다.");
  }

  if (!CONFIG.callbacks.includes(REDIRECT_URI)) {
    throw Error("Cognito에 등록된 HTTPS 홈페이지 주소에서 접속하세요.");
  }

  const base = domain();
  const verifier = random();
  const state = random();
  const nonce = random();

  const challenge = b64(
    new Uint8Array(
      await crypto.subtle.digest("SHA-256", new TextEncoder().encode(verifier)),
    ),
  );

  sessionStorage.setItem(
    TX,
    JSON.stringify({ verifier, state, nonce, created: Date.now() }),
  );

  const params = new URLSearchParams({
    client_id: CONFIG.clientId,
    response_type: "code",
    scope: "openid email",
    redirect_uri: REDIRECT_URI,
    state,
    nonce,
    code_challenge: challenge,
    code_challenge_method: "S256",
  });

  location.assign(base + (signup ? "/signup?" : "/oauth2/authorize?") + params);
}

async function logout() {
  const base = domain();
  clearSession();

  location.assign(
    base +
      "/logout?" +
      new URLSearchParams({
        client_id: CONFIG.clientId,
        logout_uri: REDIRECT_URI,
      }),
  );
}

async function action(fn) {
  if (pending) return;

  pending = true;
  $("auth-main").disabled = true;
  $("signup").disabled = true;

  try {
    await fn();
  } catch (e) {
    authStatus(e.message || "인증 요청에 실패했습니다.", true);
    $("auth").scrollIntoView({ behavior: "smooth" });
  } finally {
    pending = false;
    $("auth-main").disabled = false;
    $("signup").disabled = false;
  }
}

$("auth-main").onclick = () =>
  action(() =>
    identity && identity.exp * 1000 > Date.now() ? logout() : authorize(false),
  );

$("signup").onclick = () => action(() => authorize(true));

async function initialize() {
  renderAuth();

  const q = new URLSearchParams(location.search);

  if (q.has("code") || q.has("error")) {
    history.replaceState({}, "", location.pathname);

    const raw = sessionStorage.getItem(TX);
    sessionStorage.removeItem(TX);
    sessionStorage.removeItem(SESSION);

    if (q.has("error")) {
      throw Error("Cognito 인증이 완료되지 않았습니다: " + q.get("error"));
    }

    const tx = JSON.parse(raw || "null");

    if (
      !tx ||
      tx.state !== q.get("state") ||
      Date.now() - tx.created > 600000
    ) {
      throw Error("인증 세션이 유효하지 않습니다. 다시 로그인하세요.");
    }

    const res = await fetch(domain() + "/oauth2/token", {
      method: "POST",
      headers: { "Content-Type": "application/x-www-form-urlencoded" },
      body: new URLSearchParams({
        grant_type: "authorization_code",
        client_id: CONFIG.clientId,
        code: q.get("code"),
        redirect_uri: REDIRECT_URI,
        code_verifier: tx.verifier,
      }),
    });

    if (!res.ok) throw Error("토큰 교환에 실패했습니다.");

    const data = await res.json();
    const claims = await verifyID(data.id_token, tx.nonce);

    sessionStorage.setItem(
      SESSION,
      JSON.stringify({
        idToken: data.id_token,
        accessToken: data.access_token,
        nonce: tx.nonce,
      }),
    );

    setIdentity(claims);
  } else {
    const raw = sessionStorage.getItem(SESSION);

    if (raw) {
      const saved = JSON.parse(raw);
      setIdentity(await verifyID(saved.idToken, saved.nonce));
    }
  }

  await resumeDraft();
}

async function start() {
  $("auth-main").disabled = true;
  $("signup").disabled = true;
  $("booking").inert = true;

  try {
    CONFIG = await loadConfig();
    await initialize();
  } catch (e) {
    if (!CONFIG) {
      console.error("서비스 설정 로드 실패", e);
      $("config-error").hidden = false;
      return;
    }

    clearSession();
    authStatus(e.message || "인증 상태 확인 실패", true);
  } finally {
    if (CONFIG) {
      $("booking").inert = false;
      $("auth-main").disabled = false;
      $("signup").disabled = false;
    }
  }
}

start();
