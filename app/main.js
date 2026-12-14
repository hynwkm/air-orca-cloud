/* eslint-env browser */
"use strict";
const localPreview = !window.AIR_ORCA_CONFIG &&
  (location.protocol === "file:" ||
    ["localhost", "127.0.0.1", "[::1]"].includes(location.hostname));
const CONFIG = window.AIR_ORCA_CONFIG ?? {
  demo: localPreview,
  apiEnabled: false,
  callbacks: [],
};
const DEMO = CONFIG.demo;
// API가 연결되기 전에는 시험용 항공편과 좌석 배치만 제공한다. 인증은 배포 환경에서 Cognito를 그대로 사용한다.
const SAMPLE_DATA = DEMO || !CONFIG.apiEnabled;
const REDIRECT_URI = location.origin + "/";
const TX = "whale.oauth.tx.v2",
  SESSION = "whale.oauth.session.v2";
const $ = (id) => document.getElementById(id);
let identity = null,
  expiryTimer,
  pending = false,
  jwksPromise;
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
const today = new Date(),
  tomorrow = new Date(today);
tomorrow.setDate(today.getDate() + 1);
const after = new Date(tomorrow);
after.setDate(tomorrow.getDate() + 2);
$("depart").min = day(today);
$("depart").value = day(tomorrow);
$("return-date").min = day(tomorrow);
$("return-date").value = day(after);
$("depart").addEventListener("change", () => {
  $("return-date").min = $("depart").value;
  if ($("return-date").value < $("depart").value)
    $("return-date").value = $("depart").value;
});
for (const r of document.querySelectorAll("[name=trip]"))
  r.addEventListener("change", () => {
    const one = document.querySelector("[name=trip]:checked").value === "one";
    $("return-field").hidden = one;
    $("return-date").disabled = one;
    $("return-date").required = !one;
  });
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
for (const b of document.querySelectorAll("[data-tab]"))
  b.addEventListener("click", () => tab(b.dataset.tab));
function result(text, error = false) {
  const el = $("result");
  el.hidden = false;
  el.textContent = text;
  el.classList.toggle("error", error);
}
function apiNotice() {
  return CONFIG.apiEnabled
    ? "실시간 운항편은 항공권 예매에서 조회하세요."
    : "백엔드 API가 아직 연동되지 않았습니다.";
}
// 검색 결과, 편별 좌석, 결제 요청을 분리한다. 실제 배포에서는 서버의 응답만 신뢰한다.
const DRAFT = "whale.search.draft.v3",
  DEMODB = "whale.demo.db.v4",
  ATTEMPT = "whale.payment.attempt.v3";
let seatState = null,
  searchState = null,
  paymentBusy = false,
  searchEpoch = 0,
  pendingAttempt = null;
const money = (n) => Number(n).toLocaleString("ko-KR") + "원";
const active = () => !!identity && identity.exp * 1000 > Date.now();
const canViewSeats = () => active() || (!DEMO && !CONFIG.apiEnabled);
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
function readDB() {
  if (!DEMO) return { booked: {}, requests: {}, reservations: [] };
  return JSON.parse(
    localStorage.getItem(DEMODB) ||
      '{"booked":{},"requests":{},"reservations":[]}',
  );
}
function demoFlights(q) {
  const r = findRoute(q.from, q.to);
  if (!r) return [];
  const db = readDB();
  const pair = r.to;
  const sample =
    pair === "CJU"
      ? [2, 186, 59000, "101"]
      : pair === "NRT"
        ? [2, 158, 119000, "201"]
        : [3, 186, 109000, "301"];
  const reverse = q.from !== r.from;
  const number = "WA" + (Number(sample[3]) + (reverse ? 1 : 0));
  const id = q.date + "-" + number + "-" + q.from + "-" + q.to;
  const extra = (db.booked[id] || []).length;
  return [
    {
      id,
      number,
      from: q.from,
      to: q.to,
      date: q.date,
      departure: "09:00",
      arrival: pair === "CJU" ? "10:10" : pair === "NRT" ? "11:30" : "10:50",
      model: r.model,
      capacity: r.seats,
      available: Math.max(0, r.seats - sample[0] - sample[1] - extra),
      fare: sample[2],
      blocked: sample[0],
      confirmed: sample[1],
    },
  ];
}
function demoSeats(f) {
  const codes = seatCodes({ seats: f.capacity });
  const booked = readDB().booked[f.id] || [];
  return codes.map((code, i) => ({
    code,
    status:
      i < f.blocked
        ? "BLOCKED"
        : i < f.blocked + f.confirmed || booked.includes(code)
          ? "BOOKED"
          : "AVAILABLE",
  }));
}
// 결제 및 예약 조회의 API 계약은 백엔드 담당자와 통합해야 한다. 서버가 확정한 예약번호만 표시한다.
async function api(path, method = "GET", body, auth = false) {
  if (!CONFIG.apiEnabled)
    throw Error(
      "백엔드 API가 아직 연결되지 않았습니다. 미리보기 파일에서 시험할 수 있습니다.",
    );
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
    body: body ? JSON.stringify(body) : undefined,
    cache: "no-store",
    credentials: "omit",
  });
  if (!res.ok)
    throw Error("API 요청 실패 (" + res.status + "). 다시 확인해 주세요.");
  return { status: res.status, data: await res.json() };
}
async function flights(q) {
  return SAMPLE_DATA
    ? demoFlights(q)
    : (
        await api(
          "/flights?" +
            new URLSearchParams({
              origin_code: q.from,
              destination_code: q.to,
              departure_date: q.date,
            }),
        )
      ).data.flights;
}
async function seats(f) {
  return SAMPLE_DATA
    ? demoSeats(f)
    : (
        await api(
          "/flights/" + encodeURIComponent(f.id) + "/seats",
          "GET",
          undefined,
          true,
        )
      ).data.seats;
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
  if (!validQuery(q))
    return result(
      "노선·날짜·인원을 확인하세요. 돌아오는 날은 출발일보다 빠를 수 없습니다.",
      true,
    );
  result("항공편을 조회하고 있습니다.");
  try {
    const queries = [{ from: q.from, to: q.to, date: q.date }];
    if (q.returnDate)
      queries.push({ from: q.to, to: q.from, date: q.returnDate });
    const groups = await Promise.all(queries.map(flights));
    if (epoch !== searchEpoch) return;
    searchState = {
      q,
      groups,
      picks: groups.map((g) => g.find((f) => f.available >= q.count) || null),
    };
    renderFlights();
    result(
      SAMPLE_DATA
        ? "테스트 운항편 및 예시 재고입니다."
        : "운항편 조회 결과입니다.",
    );
    $("flight-results").scrollIntoView({ behavior: "smooth", block: "start" });
  } catch (e) {
    if (epoch === searchEpoch) result(e.message, true);
  }
}
function renderFlights() {
  const st = searchState,
    el = $("flight-cards");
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
      const ok = f.available >= st.q.count;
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
      price.textContent = money(f.fare) + " / 1인";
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
    ? canViewSeats()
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
  if (!canViewSeats()) {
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
    const d = JSON.parse(raw),
      q = d.q;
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
          g.find((f) => f.id === d.ids[i] && f.available >= q.count) || null,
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
  if (!st || !canViewSeats() || !st.picks.every(Boolean)) return;
  const epoch = searchEpoch;
  $("start-seats").disabled = true;
  try {
    const maps = await Promise.all(st.picks.map(seats));
    if (epoch !== searchEpoch || !canViewSeats()) return;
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
  const f = st.flights[st.leg],
    selected = st.selected[st.leg],
    map = $("seat-map");
  $("seat-message").textContent =
    !DEMO && !CONFIG.apiEnabled
      ? "시험 좌석입니다. API 연결 전에는 실제 예약을 확정할 수 없습니다."
      : "";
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
            : "선택 가능";
      b.setAttribute("aria-pressed", String(selected.includes(x.code)));
      b.onclick = () => {
        if (paymentBusy || pendingAttempt || st.completed) return;
        const current = selected.indexOf(x.code);
        if (current >= 0) selected[current] = null;
        else if (selected.includes(null)) selected[selected.indexOf(null)] = x.code;
        else {
          $("seat-message").textContent = "탑승객 수만큼만 선택하세요.";
          return;
        }
        pendingAttempt = null;
        b.setAttribute("aria-pressed", String(selected.includes(x.code)));
        $("seat-message").textContent = "";
        updateSeatSummary();
        if (selected.every(Boolean)) {
          const target = $("next-leg").hidden ? $("passenger-section") : $("next-leg");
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
    return { passengerRef: i + 1, title, family: nameField("성"), given: nameField("이름") };
  });
}
function readyToPay(st) {
  return st && !st.completed && !paymentBusy &&
    st.selected.every((leg) => leg.every(Boolean)) &&
    st.people.every(({ family, given }) =>
      [family, given].every((input) => input.value.trim() && input.validity.valid));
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
  $("next-leg").textContent = missing === 1 ? "오는 편 좌석 선택하기" : "가는 편 좌석 선택하기";
  st.people.forEach(({ title, family, given }, i) => {
    title.textContent = "승객 " + (i + 1) + " · " +
      st.selected.map((leg, j) => (j ? "오는 편 " : "가는 편 ") + (leg[i] || "미선택")).join(" · ");
    family.disabled = given.disabled = paymentBusy || !!pendingAttempt || !!st.completed;
  });
  $("confirm-seats").disabled = !readyToPay(st);
  $("passenger-hint").textContent = st.completed || paymentBusy ? "" :
    missing >= 0 ? (missing ? "오는 편" : "가는 편") + " 좌석을 " +
      st.selected[missing].filter((seat) => !seat).length + "석 더 선택하세요." :
    !readyToPay(st) ? "모든 승객의 성과 이름을 입력하세요." : "";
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
    name.textContent = "승객 " + passengerRef + " · " + familyName + " " + givenName;
    const seats = document.createElement("span");
    seats.textContent = legs.map((leg, j) =>
      (j ? "오는 편 " : "가는 편 ") + leg.seats[i]).join(" / ");
    row.append(name, seats);
    el.append(row);
  });
  legs.forEach((l, i) => {
    const route = findRoute(l.from, l.to),
      block = document.createElement("section");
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
      const dt = document.createElement("dt"),
        dd = document.createElement("dd");
      dt.textContent = label;
      dd.textContent = value;
      dl.append(dt, dd);
    }
    block.append(h, dl);
    el.append(block);
  });
  const total = document.createElement("div");
  total.className = "pay-total";
  const label = document.createElement("span"),
    amount = document.createElement("strong");
  label.textContent = "총 결제 금액";
  amount.textContent = money(
    legs.reduce((n, l) => n + l.fare * l.seats.length, 0),
  );
  total.append(label, amount);
  el.append(total);
}
let review = null;
$("confirm-seats").onclick = () => {
  if (!canViewSeats() || !readyToPay(seatState)) return;
  const legs = itinerary(seatState);
  const passengers = seatState.people.map(({ passengerRef, family, given }) => ({
    passengerRef, familyName: family.value.trim(), givenName: given.value.trim(),
  }));
  review = { st: seatState, legs, passengers };
  renderPaymentSummary(legs, passengers);
  $("payment-help").textContent = DEMO
    ? "테스트 결제입니다. 실제 청구 없이 이 브라우저의 내 예약에 저장됩니다."
    : !CONFIG.apiEnabled
      ? "API 미연결 상태입니다. 결제 내용만 확인할 수 있으며 실제 접수 및 예약 확정은 불가능합니다."
      : "실제 청구 및 카드 정보 입력 없음 · 좌석은 서버 확정 시 예약됩니다.";
  $("payment-checked").checked = false;
  updatePaymentButton();
  $("payment-dialog").showModal();
};
function updatePaymentButton() {
  for (const b of document.querySelectorAll("[data-pay]"))
    b.disabled = !$("payment-checked").checked || (!DEMO && !CONFIG.apiEnabled) || !active();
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
  h.textContent = DEMO
    ? "테스트 예약이 확정되었습니다"
    : "예약이 확정되었습니다";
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
    tab("lookup", /^[0-9]{6}$/.test(String(number)) ? String(number) : "");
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
  if (!/^[0-9]{6}$/.test(String(number))) {
    const note = document.createElement("p");
    note.className = "muted";
    note.textContent =
      "서버에서 발급한 기존 형식의 예약번호입니다. 내 예약에서 전체 조회를 이용하세요.";
    el.append(note);
  }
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
// 독립 데모에서만 브라우저 저장소를 사용한다. Web Locks는 동일 출처 탭의 동시 확정을 직렬화한다.
// 예약번호는 숫자 6자리로 발급하며 취소된 예약번호도 재사용하지 않는다.
function generateReservationNumber(db) {
  const used = new Set(db.reservations.map((r) => String(r.reservationNumber)));
  const start = crypto.getRandomValues(new Uint32Array(1))[0] % 900000;
  for (let i = 0; i < 900000; i++) {
    const number = String(100000 + ((start + i) % 900000));
    if (!used.has(number)) return number;
  }
  throw Error("발급 가능한 예약번호가 없습니다.");
}
async function demoSubmit(req, owner, fl) {
  await sleep(600);
  const commit = () => {
    const db = readDB(),
      key = owner + "|" + req.requestId;
    const fingerprint = JSON.stringify({
      outcome: req.outcome,
      legs: req.legs,
    });
    if (db.requests[key]) {
      if (db.requests[key].fingerprint !== fingerprint)
        throw Error("같은 요청 ID의 내용이 변경되었습니다.");
      return db.requests[key].result;
    }
    let status =
      req.outcome === "DECLINE"
        ? "DECLINED"
        : req.outcome === "CANCEL"
          ? "CANCELLED"
          : "CONFIRMED";
    if (
      status === "CONFIRMED" &&
      req.legs.some((l, i) => {
        const available = demoSeats(fl[i])
          .filter((x) => x.status === "AVAILABLE")
          .map((x) => x.code);
        return l.seats.some((x) => !available.includes(x));
      })
    )
      status = "SEAT_CONFLICT";
    let reservationNumber;
    if (status === "CONFIRMED") {
      reservationNumber = generateReservationNumber(db);
      for (const l of req.legs)
        db.booked[l.flightId] = [...(db.booked[l.flightId] || []), ...l.seats];
      db.reservations.push({
        owner,
        reservationNumber,
        status,
        legs: req.legs,
      });
    }
    const out = { status, reservationNumber };
    db.requests[key] = { fingerprint, result: out };
    localStorage.setItem(DEMODB, JSON.stringify(db));
    return out;
  };
  return navigator.locks
    ? await navigator.locks.request(DEMODB, commit)
    : commit();
}
async function realSubmit(req) {
  const res = await api("/payments", "POST", req, true);
  if (res.status !== 202 || !res.data.confirmationToken)
    throw Error(
      "접수 확인 토큰을 받지 못했습니다. 같은 요청으로 재시도하세요.",
    );
  const token = res.data.confirmationToken;
  for (let i = 0; i < 15; i++) {
    await sleep(i ? 2000 : 700);
    const r = (
      await api("/payments/result", "POST", { confirmationToken: token }, true)
    ).data;
    if (
      ["CONFIRMED", "DECLINED", "CANCELLED", "SEAT_CONFLICT"].includes(r.status)
    )
      return r;
    if (i === 4) payStatus("확인 지연: 서버의 최종 결과를 기다리고 있습니다.");
  }
  throw Error("확인 지연: 같은 요청으로 결과를 다시 확인하세요.");
}
async function submitPayment(outcome) {
  if (outcome !== "APPROVE") return;
  if (!DEMO && !CONFIG.apiEnabled) return;
  if (!active() || !readyToPay(seatState) || review?.st !== seatState ||
      !$("payment-checked").checked || !$("payment-dialog").open) return;
  const st = seatState,
    owner = identity.sub;
  const snapshot = review;
  const { legs, passengers } = snapshot;
  const payload = {
    outcome, passengers,
    legs: legs.map((leg) => ({
      flightId: leg.flightId,
      assignments: passengers.map(({ passengerRef }, i) => ({
        passengerRef, seatNo: leg.seats[i],
      })),
    })),
  };
  // 재시도에는 요청 ID와 해시만 저장하고 승객 이름은 저장하지 않는다.
  const signature = b64(new Uint8Array(await crypto.subtle.digest(
    "SHA-256", new TextEncoder().encode(JSON.stringify(payload)),
  )));
  if (paymentBusy || review !== snapshot || seatState !== st || !active() ||
      identity.sub !== owner || !$("payment-dialog").open || !$("payment-checked").checked) return;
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
  if (!pendingAttempt)
    pendingAttempt = saved || { signature, requestId: random() };
  sessionStorage.setItem(attemptKey, JSON.stringify(pendingAttempt));
  const req = { ...payload, requestId: pendingAttempt.requestId };
  $("payment-dialog").close();
  paymentBusy = true;
  updateSeatSummary();
  payStatus("처리 중 · 서버 확정 결과를 기다립니다.");
  try {
    const r = DEMO
      ? await demoSubmit({ ...req, legs }, owner, st.flights)
      : await realSubmit(req);
    if (!active() || identity.sub !== owner) return;
    if (r.status === "CONFIRMED" && !r.reservationNumber)
      throw Error("예약번호가 누락되었습니다.");
    if (
      !["CONFIRMED", "DECLINED", "CANCELLED", "SEAT_CONFLICT"].includes(
        r.status,
      )
    )
      throw Error("최종 결과를 확인하지 못했습니다.");
    pendingAttempt = null;
    sessionStorage.removeItem(attemptKey);
    if (r.status === "CONFIRMED" && r.reservationNumber) {
      payStatus(
        (DEMO ? "테스트 예약 확정 · 예시 예약번호 " : "예약 확정 · 예약번호 ") +
          r.reservationNumber +
          "\n" +
          describe(legs),
      );
      st.completed = true;
      for (const { family, given } of st.people) {
        family.value = "";
        given.value = "";
      }
      $("confirm-seats").hidden = true;
      showReceipt(r.reservationNumber, legs);
    } else if (r.status === "DECLINED")
      payStatus(
        "결제 거절 (DECLINED) · 예약 및 좌석 재고는 변경되지 않았습니다.",
        true,
      );
    else if (r.status === "CANCELLED")
      payStatus("결제 취소 (CANCELLED) · 여정으로 돌아왔습니다.");
    else if (r.status === "SEAT_CONFLICT") {
      payStatus(
        "결제 거절: 다른 고객이 먼저 예약한 좌석입니다. 좌석을 다시 선택하세요.",
        true,
      );
      st.maps = await Promise.all(st.flights.map(seats));
      st.selected = st.flights.map(() => Array(st.count).fill(null));
      renderSeats();
    } else throw Error("확정 결과를 확인하지 못했습니다.");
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
for (const b of document.querySelectorAll("[data-pay]"))
  b.onclick = () => submitPayment(b.dataset.pay);
// 본인 예약 목록 및 상세는 서버에서 인증 주체로 제한해야 한다.
// 현재 배포본에는 확정 예약 취소 API가 없으므로 실제 취소 성공을 흉내 내지 않는다.
let cancellationBusy = false;
function reservationNotice(message, error = false) {
  const el = $("reservation-notice");
  el.hidden = !message;
  el.textContent = message;
  el.classList.toggle("error", error);
}
async function demoCancelReservation(owner, number) {
  const commit = () => {
    const db = readDB();
    const r = db.reservations.find(
      (x) => x.owner === owner && x.reservationNumber === number,
    );
    if (!r) throw Error("본인의 예약을 찾을 수 없습니다.");
    if (r.status === "CANCELLED") return;
    if (r.status !== "CONFIRMED")
      throw Error("확정된 예약만 취소할 수 있습니다.");
    for (const l of r.legs) {
      db.booked[l.flightId] = (db.booked[l.flightId] || []).filter(
        (code) => !l.seats.includes(code),
      );
    }
    r.status = "CANCELLED";
    localStorage.setItem(DEMODB, JSON.stringify(db));
  };
  return navigator.locks
    ? await navigator.locks.request(DEMODB, commit)
    : commit();
}
function confirmCancel(number) {
  return new Promise((resolve) => {
    const d = document.createElement("dialog");
    d.className = "dialog";
    const h = document.createElement("h2");
    h.textContent = "예약 취소 확인";
    const p = document.createElement("p");
    p.textContent =
      "예약번호 " +
      number +
      "을 취소하시겠습니까? 모든 승객의 전 구간 좌석이 반환됩니다.";
    const yes = document.createElement("button");
    yes.type = "button";
    yes.className = "primary";
    yes.textContent = "예약 취소 확정";
    const no = document.createElement("button");
    no.type = "button";
    no.className = "secondary-btn";
    no.textContent = "돌아가기";
    let agreed = false;
    yes.onclick = () => {
      agreed = true;
      d.close();
    };
    no.onclick = () => d.close();
    d.addEventListener(
      "close",
      () => {
        d.remove();
        resolve(agreed);
      },
      { once: true },
    );
    d.append(h, p, yes, no);
    document.body.append(d);
    d.showModal();
  });
}
async function cancelReservation(number, button) {
  if (!DEMO || !active() || cancellationBusy) return;
  const owner = identity.sub;
  if (!(await confirmCancel(number)) || !active() || owner !== identity.sub) return;
  cancellationBusy = true;
  button.disabled = true;
  reservationNotice("예약 취소 처리 중입니다.");
  try {
    await demoCancelReservation(owner, number);
    if (!active() || identity.sub !== owner) return;
    await loadReservations();
    reservationNotice(
      "예약 취소 완료 · 예약번호 " + number + " · 좌석 반환 완료",
    );
  } catch (e) {
    if (active() && identity.sub === owner) reservationNotice(e.message, true);
  } finally {
    cancellationBusy = false;
    if (button.isConnected) button.disabled = false;
  }
}
async function loadReservations() {
  if (!active()) return;
  const owner = identity.sub,
    el = $("reservations");
  el.replaceChildren();
  try {
    const list = DEMO
      ? readDB().reservations.filter((x) => x.owner === owner).reverse()
      : (await api("/reservations", "GET", undefined, true)).data.reservations;
    if (!active() || identity.sub !== owner) return;
    const filter = $("booking-number").value.trim().toUpperCase();
    const rows = list.filter(
      (r) => !filter || String(r.reservationNumber).toUpperCase() === filter,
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
      summary.textContent = "예약번호 " + r.reservationNumber + " · " +
        (statusLabel[r.status] || r.status);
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
        button.disabled = !DEMO;
        button.onclick = () => cancelReservation(r.reservationNumber, button);
        tools.append(button);
        if (!DEMO) {
          const note = document.createElement("small");
          note.textContent = "취소 API 연동 후 이용 가능합니다.";
          tools.append(note);
        }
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
  const a = $("schedule-from").value,
    b = $("schedule-to").value,
    r = findRoute(a, b);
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
      apiNotice(),
  );
};
for (const b of document.querySelectorAll("[data-dest]"))
  b.onclick = () => {
    tab("flight");
    const route = routes.find((r) => r.to === b.dataset.dest);
    if (!route) return;
    $("from").value = route.from;
    syncRoute("from", "to", route.to);
    refreshRouteHint();
    $("booking").scrollIntoView({ behavior: "smooth" });
  };
for (const b of document.querySelectorAll("[data-action]"))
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
function authStatus(message, error = false) {
  $("auth-status").textContent = message;
  $("auth-status").style.color = error ? "#a12e2e" : "";
}
function renderAuth() {
  const active = !!identity && identity.exp * 1000 > Date.now();
  $("auth-main").textContent = active ? "로그아웃" : "로그인";
  $("signup").hidden = active;
  $("auth-sep").hidden = active;
  $("greeting").hidden = !active;
  $("greeting").textContent = active ? "회원님 환영합니다" : "";
  $("account").textContent = active
    ? identity.email || identity["cognito:username"] || "회원"
    : "";
  if (active)
    authStatus(DEMO ? "테스트 로그인 상태입니다." : "로그인되었습니다.");
  else authStatus("로그인 후 회원 서비스를 이용할 수 있습니다.");
}
function setIdentity(claims) {
  identity = claims;
  clearTimeout(expiryTimer);
  renderAuth();
  if (claims)
    expiryTimer = setTimeout(
      () => {
        clearSession();
        authStatus("로그인이 만료되었습니다. 다시 로그인하세요.");
      },
      Math.max(0, Math.min(2147483647, claims.exp * 1000 - Date.now())),
    );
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
  )
    throw Error("Cognito 도메인 설정을 확인하세요.");
  return u.origin;
}
function decodePart(v) {
  return JSON.parse(new TextDecoder().decode(unb64(v)));
}
async function verifyID(token, nonce) {
  const parts = token.split(".");
  if (parts.length !== 3) throw Error("ID 토큰 형식 오류");
  const h = decodePart(parts[0]),
    c = decodePart(parts[1]);
  if (
    h.alg !== "RS256" ||
    c.iss !== CONFIG.issuer ||
    c.aud !== CONFIG.clientId ||
    c.token_use !== "id" ||
    !Number.isFinite(c.exp) ||
    c.exp * 1000 <= Date.now() ||
    !nonce ||
    c.nonce !== nonce
  )
    throw Error("ID 토큰 검증에 실패했습니다.");
  if (!jwksPromise)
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
  let keys = await jwksPromise;
  let jwk = keys.keys.find((k) => k.kid === h.kid && k.kty === "RSA");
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
  if (DEMO) {
    $("dialog-title").textContent = signup
      ? "회원가입 미리보기"
      : "로그인 미리보기";
    $("demo-confirm").textContent = signup
      ? "테스트 가입 후 로그인"
      : "테스트 로그인";
    $("demo-dialog").showModal();
    return;
  }
  if (!CONFIG.domain || !CONFIG.clientId || !CONFIG.issuer)
    throw Error("로그인 설정을 불러오지 못했습니다.");
  if (!CONFIG.callbacks.includes(REDIRECT_URI))
    throw Error("Cognito에 등록된 HTTPS 홈페이지 주소에서 접속하세요.");
  const base = domain(),
    verifier = random(),
    state = random(),
    nonce = random();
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
  if (DEMO) {
    clearSession();
    if (localPreview) sessionStorage.setItem(SESSION, "signed-out");
    return;
  }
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
$("close-dialog").onclick = () => $("demo-dialog").close();
$("demo-confirm").onclick = () => {
  $("demo-dialog").close();
  const account = $("demo-account").value;
  setIdentity({
    sub: "demo-" + account,
    email: "테스트 고객 " + account,
    exp: Math.floor(Date.now() / 1000) + 3600,
  });
  sessionStorage.setItem(SESSION, "demo-" + account);
  resumeDraft();
};
async function initialize() {
  renderAuth();
  $("demo-banner").hidden = !DEMO;
  $("sample-banner").hidden = DEMO || CONFIG.apiEnabled;
  if (DEMO) {
    const account = sessionStorage.getItem(SESSION) ?? (localPreview ? "demo-A" : null);
    if (["demo-A", "demo-B"].includes(account))
      setIdentity({
        sub: account,
        email: "테스트 고객 " + account.slice(-1),
        exp: Math.floor(Date.now() / 1000) + 3600,
      });
    await resumeDraft();
    return;
  }
  const q = new URLSearchParams(location.search);
  if (q.has("code") || q.has("error")) {
    history.replaceState({}, "", location.pathname);
    const raw = sessionStorage.getItem(TX);
    sessionStorage.removeItem(TX);
    sessionStorage.removeItem(SESSION);
    if (q.has("error"))
      throw Error("Cognito 인증이 완료되지 않았습니다: " + q.get("error"));
    const tx = JSON.parse(raw || "null");
    if (!tx || tx.state !== q.get("state") || Date.now() - tx.created > 600000)
      throw Error("인증 세션이 유효하지 않습니다. 다시 로그인하세요.");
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
$("auth-main").disabled = true;
$("signup").disabled = true;
initialize()
  .catch((e) => {
    clearSession();
    authStatus(e.message || "인증 상태 확인 실패", true);
  })
  .finally(() => {
    $("auth-main").disabled = false;
    $("signup").disabled = false;
  });
