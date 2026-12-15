'use strict'
const $ = (id) => document.getElementById(id)
let signedIn = false
let epoch = 0
let searchSeq = 0
let pending = false
let logoutPending = false
const airports = {
  GMP: '김포',
  ICN: '인천',
  CJU: '제주',
  NRT: '도쿄(나리타)',
  KIX: '오사카(간사이)'
}
const labels = {
  CONFIRMED: ['확정', ''],
  PARTIALLY_CANCELLED: ['부분 취소', 'partial'],
  CANCELLED: ['취소', 'cancel'],
  SCHEDULED: ['운항 예정', 'neutral'],
  DEPARTED: ['출발 완료', 'neutral']
}
function el (tag, text, cls) {
  const n = document.createElement(tag)
  if (text != null) n.textContent = String(text)
  if (cls) n.className = cls
  return n
}
function badge (value) {
  const [text, cls] = Object.hasOwn(labels, value)
    ? labels[value]
    : ['확인 불가', 'neutral']
  return el('span', text, 'status ' + cls)
}
function time (value) {
  if (!value) return '확인 불가'
  const d = new Date(value)
  return Number.isNaN(d.getTime())
    ? '확인 불가'
    : new Intl.DateTimeFormat('ko-KR', {
      timeZone: 'Asia/Seoul',
      year: 'numeric',
      month: '2-digit',
      day: '2-digit',
      hour: '2-digit',
      minute: '2-digit',
      second: '2-digit',
      hourCycle: 'h23'
    }).format(d)
}
async function api (path, body) {
  let response, data
  const controller = new AbortController()
  const timer = setTimeout(() => controller.abort(), 25000)
  try {
    response = await fetch(path, {
      method: body === undefined ? 'GET' : 'POST',
      headers: body === undefined ? {} : { 'Content-Type': 'application/json' },
      body: body === undefined ? undefined : JSON.stringify(body),
      credentials: 'same-origin',
      cache: 'no-store',
      signal: controller.signal
    })
    data = await response.json().catch(() => null)
  } catch {
    throw new Error('서버에 연결할 수 없습니다. 잠시 후 다시 시도해 주세요.')
  } finally {
    clearTimeout(timer)
  }
  if (!response.ok || !data || data.success !== true) {
    const msg =
      response.status === 429
        ? '로그인 요청이 너무 많습니다. 잠시 후 다시 시도해 주세요.'
        : response.status >= 500
          ? '지금은 조회 서비스를 이용할 수 없습니다. 잠시 후 다시 시도해 주세요.'
          : data?.message || '요청을 처리할 수 없습니다.'
    throw Object.assign(new Error(msg), { status: response.status })
  }
  return data
}
function clearResults () {
  $('results').replaceChildren()
  $('feedback').textContent = ''
  $('feedback').className = 'feedback'
  $('pnr').removeAttribute('aria-invalid')
}

function dbSourceInfo (source) {
  if (source === 'aws') {
    return ['실시간 서버 조회', 'status db-aws']
  }
  if (source === 'onprem') {
    return ['백업 서버 조회', 'status db-onprem']
  }
  return ['DB 확인 불가', 'status neutral']
}

function updateDbSourceBadge (source, loading = false) {
  const elBadge = $('db-source-badge')
  if (!elBadge) return
  if (loading) {
    elBadge.textContent = 'DB 확인 중'
    elBadge.className = 'status neutral'
    return
  }
  const [text, cls] = dbSourceInfo(source)
  elBadge.textContent = text
  elBadge.className = cls
}

function heartbeat (h, loading = false, dbSource = null) {
  updateDbSourceBadge(dbSource, loading)

  // 데이터 반영 상태 확인 중
  if (loading) {
    $('heartbeat-status').textContent = '확인 중'
    $('heartbeat-status').className = 'status neutral'

    $('heartbeat-time').textContent = '반영 시각 확인 중'
    $('heartbeat-note').textContent = ''

    return
  }

  // 데이터 반영 상태별 표시
  const map = {
    RECENT: ['최신', 'status'],
    STALE: ['반영 지연', 'status partial'],
    UNKNOWN: ['확인 불가', 'status neutral']
  }

  const [text, cls] = Object.hasOwn(map, h?.status)
    ? map[h.status]
    : map.UNKNOWN

  $('heartbeat-status').textContent = text
  $('heartbeat-status').className = cls

  // 반영 확인 시각 표시
  const validAge = Number.isFinite(h?.age_seconds) && h.age_seconds >= 0

  const checkedTime = time(h?.source_at_kst)

  if (h?.source_at_kst && checkedTime !== '확인 불가' && validAge) {
    $('heartbeat-time').textContent =
      '마지막 반영 확인: ' +
      checkedTime +
      ' (KST) · 확인 시점 기준 ' +
      h.age_seconds +
      '초 전'
  } else {
    $('heartbeat-time').textContent = '반영 시각을 확인할 수 없습니다.'
  }

  // 데이터 반영 관련 이용 안내
  $('heartbeat-note').textContent =
    '최근 예약 내역은 반영까지 시간이 걸릴 수 있습니다.'
}

function resetLogin (message = '') {
  epoch++
  searchSeq++
  signedIn = false
  pending = false
  logoutPending = false
  $('nav-title').textContent = '임직원 로그인'
  $('userbar').hidden = true
  $('lookup-view').hidden = true
  $('login-view').hidden = false
  $('username').textContent = ''
  $('login').reset()
  $('search').reset()
  clearResults()
  heartbeat(null)
  $('login-error').textContent = message
  $('login-button').disabled = false
  $('logout').disabled = false
  $('search-button').disabled = false
  $('pnr').disabled = false
}
function enter (username) {
  epoch++
  searchSeq++
  signedIn = true
  pending = false
  logoutPending = false
  $('nav-title').textContent = '임직원 예약 조회'
  $('login').reset()
  $('login-error').textContent = ''
  $('search').reset()
  clearResults()
  heartbeat(null, true)
  $('username').textContent = username
  $('userbar').hidden = false
  $('login-view').hidden = true
  $('lookup-view').hidden = false
  $('logout').disabled = false
  $('search-button').disabled = false
  $('pnr').disabled = false
  $('pnr').focus()
  refreshHeartbeat()
}
async function refreshHeartbeat () {
  const e = epoch
  const s = searchSeq
  try {
    const d = await api('/api/replication/status')
    if (signedIn && e === epoch && s === searchSeq) heartbeat(d.heartbeat, false, d.db_source)
  } catch (err) {
    if (e !== epoch || s !== searchSeq) return
    if (err.status === 401) { resetLogin('로그인 시간이 만료되었습니다. 다시 로그인해 주세요.') } else heartbeat(null)
  }
}
function station (code, value) {
  const n = el('div', null, 'station')
  n.append(el('div', code, 'airport'))
  if (Object.hasOwn(airports, code)) n.append(el('p', airports[code], 'city'))
  n.append(el('p', time(value), 'time'))
  return n
}
function render (data) {
  if (!Array.isArray(data.items) || !data.items.length) { throw new Error('예약 상세 응답을 확인할 수 없습니다.') }
  const groups = new Map()
  for (const i of data.items) {
    const key = JSON.stringify([
      i.flight_no,
      i.origin_code,
      i.destination_code,
      i.departure_at_kst,
      i.arrival_at_kst
    ])
    if (!groups.has(key)) groups.set(key, [])
    groups.get(key).push(i)
  }
  const summary = el('section', null, 'summary')
  const top = el('div', null, 'card-head')
  const key = el('div', null, 'key')
  key.append(el('h2', data.pnr, 'pnr'), badge(data.reservation_status))
  top.append(
    key,
    el(
      'span',
      `예약 인원 ${new Set(data.items.map((i) => i.passenger_ref)).size}명 · ${groups.size}구간`,
      'hint'
    )
  )
  const [sourceText, sourceCls] = dbSourceInfo(data.db_source)
  const meta = el('div', null, 'meta')
  meta.append(
    el('span', '예약 정보 변경 : ' + (data.version ?? '확인 불가'), 'hint'),
    el('span', sourceText, sourceCls)
  )
  summary.append(top, meta)
  const sub = el('div', null, 'section-head')
  sub.append(
    el('h2', '여정 및 승객 정보'),
    el('span', '모든 시각은 한국 시간 기준입니다.', 'hint')
  )
  const fragment = document.createDocumentFragment()
  fragment.append(summary, sub)
  let index = 0
  for (const items of groups.values()) {
    const f = items[0]
    const card = el('article', null, 'segment')
    const head = el('div', null, 'card-head leg-top')
    head.append(
      el('h3', `${++index}구간 · ${f.flight_no}`),
      badge(f.flight_status)
    )
    const path = el('div', null, 'stations')
    path.append(
      station(f.origin_code, f.departure_at_kst),
      el('span', null, 'route-line'),
      station(f.destination_code, f.arrival_at_kst)
    )
    const wrap = el('div', null, 'scroll')
    const table = el('table', null, 'passengers')
    table.setAttribute('aria-label', f.flight_no + ' 승객별 예약 상세')
    const tr = table.createTHead().insertRow()
    for (const t of ['승객명', '좌석', '예약 상태', '예약 운임']) {
      const th = el('th', t)
      th.scope = 'col'
      tr.append(th)
    }
    const body = table.createTBody()
    for (const i of items) {
      const row = body.insertRow()
      row.insertCell().textContent = i.passenger_name ?? '확인 불가'
      row.insertCell().textContent =
        i.seat_no ?? (i.cancelled ? '배정 해제' : '미배정')
      row.insertCell().append(badge(i.cancelled ? 'CANCELLED' : i.leg_status))
      row.insertCell().textContent = Number.isFinite(i.booked_fare_krw)
        ? i.booked_fare_krw.toLocaleString('ko-KR') + '원'
        : '확인 불가'
    }
    wrap.append(table)
    card.append(head, path, wrap)
    fragment.append(card)
  }
  $('results').replaceChildren(fragment)
}
$('login').addEventListener('submit', async (e) => {
  e.preventDefault()
  if (pending || signedIn) return
  const username = $('staff-id').value.trim()
  const password = $('staff-pw').value
  if (!username || !password) {
    $('login-error').textContent = '아이디와 비밀번호를 입력해 주세요.'
    return
  }
  pending = true
  $('login-button').disabled = true
  $('login-error').textContent = ''
  const token = epoch
  try {
    const d = await api('/api/login', { username, password })
    if (token === epoch) enter(d.username)
  } catch (err) {
    if (token === epoch) {
      $('login-error').textContent = err.message
      $('staff-pw').value = ''
      $('staff-pw').focus()
    }
  } finally {
    pending = false
    $('login-button').disabled = false
  }
})
$('search').addEventListener('submit', async (e) => {
  e.preventDefault()
  if (!signedIn || logoutPending || $('logout').disabled) return
  const s = ++searchSeq
  const token = epoch
  clearResults()
  const pnr = $('pnr').value.trim().toUpperCase()
  $('pnr').value = pnr
  if (!/^[A-Z0-9]{6}$/.test(pnr)) {
    $('pnr').setAttribute('aria-invalid', 'true')
    $('feedback').className = 'feedback error'
    $('feedback').textContent = '예약번호는 영문·숫자 6자리로 입력해 주세요.'
    return
  }
  $('search-button').disabled = true
  $('feedback').textContent = '조회 중 입니다.'
  try {
    const d = await api('/api/reservations', { pnr })
    if (token !== epoch || s !== searchSeq || !signedIn) return
    heartbeat(d.heartbeat, false, d.db_source)
    $('feedback').className =
      'feedback' +
      (!d.found || d.heartbeat?.status !== 'RECENT' ? ' warning' : '')
    $('feedback').textContent = [
      d.found ? '' : d.message || '조회된 예약이 없습니다.',
      d.notice
    ]
      .filter(Boolean)
      .join('\n')
    if (d.found) render(d)
  } catch (err) {
    if (token !== epoch || s !== searchSeq) return
    if (err.status === 401) { resetLogin('로그인 시간이 만료되었습니다. 다시 로그인해 주세요.') } else {
      clearResults()
      heartbeat(null)
      $('feedback').className = 'feedback error'
      $('feedback').textContent = err.message
    }
  } finally {
    if (token === epoch && s === searchSeq) $('search-button').disabled = false
  }
})
$('pnr').addEventListener('input', () => {
  if (logoutPending) return
  searchSeq++
  clearResults()
  $('search-button').disabled = false
})
$('logout').addEventListener('click', async () => {
  if (!signedIn) return
  logoutPending = true
  $('pnr').disabled = true
  const token = ++epoch
  searchSeq++
  $('logout').disabled = true
  $('search-button').disabled = true
  clearResults()
  $('search').reset()
  try {
    await api('/api/logout', {})
    if (token === epoch) resetLogin()
  } catch (err) {
    if (token === epoch) {
      $('feedback').className = 'feedback error'
      $('feedback').textContent =
        '로그아웃 여부를 확인할 수 없습니다. 다시 시도해 주세요.'
      $('logout').disabled =
        false /* keep search disabled until logout succeeds */
    }
  }
})
let sessionCheck = false
async function checkSession (initial = false) {
  if (sessionCheck || pending || logoutPending || $('logout').disabled) return
  sessionCheck = true
  const token = epoch
  try {
    const d = await api('/api/session')
    if (token !== epoch) return
    if (!signedIn) enter(d.username)
  } catch (err) {
    if (token !== epoch) return
    if (err.status === 401) {
      resetLogin(
        initial ? '' : '로그인 시간이 만료되었습니다. 다시 로그인해 주세요.'
      )
    } else resetLogin(err.message)
  } finally {
    sessionCheck = false
    if (!signedIn) $('login-button').disabled = false
  }
}
window.addEventListener('pageshow', (e) => {
  if (e.persisted) {
    clearResults()
    checkSession()
  }
})
// Check authentication when returning to the tab; never store reservation data locally.
document.addEventListener('visibilitychange', () => {
  if (document.visibilityState === 'visible' && signedIn) checkSession()
})
setInterval(() => {
  if (signedIn) checkSession()
}, 30000)
checkSession(true)
