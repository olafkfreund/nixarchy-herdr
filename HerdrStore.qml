pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons

// Collection shared by every HerdrModel (each bar and the menu): the herdr
// list, the remote hosts, the herdr-core subscription and the app list, with
// every process and timer they need. Each model keeps what it draws and how
// you move through it, and tells the store when it opens and closes.
Singleton {
  id: root

  // The script sits next to this file, as it does for the model.
  readonly property string script:
    Qt.resolvedUrl("bin/herdr-sessions").toString().replace(/^file:\/\//, "")

  // Who is watching: token -> { remote, opened }. Replaced, never mutated, so
  // the bindings below see every change.
  property var consumers: ({})
  // False with nobody attached: nothing runs, and a late answer starts nothing.
  property bool active: false
  readonly property bool anyAttached: consumerCount(false, false, false) > 0
  readonly property bool anyOpen: consumerCount(true, false, false) > 0
  readonly property bool anyRemoteOpen: consumerCount(true, true, false) > 0
  readonly property bool anyRemoteAttached: consumerCount(false, true, false) > 0
  readonly property bool anyLocalAttached: consumerCount(false, false, true) > 0
  // Bumped when the last remote consumer closes: an app-list started for it
  // must not bring the host rows back.
  property int remoteGen: 0
  // Blocked and working over this machine's rows only, for the poll rate:
  // each surface counts its own scope for its badge.
  property int demandBlocked: 0
  property int demandWorking: 0

  // After every change to the collected data; each model rebuilds its rows.
  signal changed()
  // Every local list completion, success or failure (the model retries its
  // text-size file here).
  signal listCompleted()

  function consumerCount(opened, remote, local) {
    var n = 0
    for (var t in consumers) {
      var c = consumers[t]
      if (opened && !c.opened) continue
      if (remote && !c.remote) continue
      if (local && c.remote) continue
      n++
    }
    return n
  }

  function setConsumer(token, entry) {
    var next = {}
    for (var t in consumers) if (t !== String(token)) next[t] = consumers[t]
    if (entry) next[token] = entry
    consumers = next
  }

  // A model joins with its current state; an open one refreshes at once.
  function attach(token, remote, opened) {
    setConsumer(token, { remote: remote === true, opened: false })
    if (!active) {
      active = true
      hcAvailable = true
      appStart()
    }
    if (opened) setOpened(token, true)
  }

  function setOpened(token, opened) {
    var c = consumers[token]
    if (!c || c.opened === (opened === true)) return
    var remoteBefore = anyRemoteOpen
    setConsumer(token, { remote: c.remote, opened: opened === true })
    if (opened) {
      if (c.remote) {
        hostState = ({})
        hostError = ({})
        // A poll still exiting from the last opening starts over when it does.
        for (var p = 0; p < hostPolls.count; p++) {
          var old = hostPolls.objectAt(p)
          if (old && old.running) old.restartPending = true
        }
        // An app-list still out that will not keep host rows (local-only, or
        // from before the last remote close) is asked again with --remote (P5).
        if (appListProc.open && (!appListProc.remote || appListProc.remoteGen !== remoteGen)) appDirty = true
      }
      refresh()
    } else if (remoteBefore && !anyRemoteOpen) {
      remoteClosed()
    }
  }

  // The last remote surface closed: every ssh call stops, including the ones
  // still out, and whatever they were going to say is out of date.
  function remoteClosed() {
    pollGen++
    remoteGen++
    for (var i = 0; i < hostPolls.count; i++) {
      var poll = hostPolls.objectAt(i)
      if (poll) poll.running = false
    }
    appHostSessions = []
    notify()
  }

  function detach(token) {
    if (!consumers[token]) return
    var remoteBefore = anyRemoteOpen
    setConsumer(token, null)
    if (remoteBefore && !anyRemoteOpen) remoteClosed()
    if (!anyAttached) stop()
  }

  // Nobody left: stop everything, and drop whatever is still on its way.
  function stop() {
    active = false
    appCoalesce.stop()
    appWatchdog.stop()
    appRetry.stop()
    appBackoff.stop()
    settleTimer.stop()
    blinkTimer.stop()
    appDirty = false
    pollGen++
    appGen++
    remoteGen++
    // Half-collected answers are dropped too, so a restart starts clean.
    listProc.open = false
    listProc.gotOut = false
    listProc.gotExit = false
    listProc.running = false
    appListProc.open = false
    appListProc.gotOut = false
    appListProc.gotExit = false
    appListProc.running = false
    appSubProc.launched = false
    appSubProc.running = false
    appSubLive = false
    alertKept = { list: null, app: null }
    for (var i = 0; i < hostPolls.count; i++) {
      var poll = hostPolls.objectAt(i)
      if (poll) { poll.restartPending = false; poll.open = false; poll.running = false }
    }
  }

  // Attention over everything held, the poll-rate counts over this machine's
  // rows, then every model rebuilds.
  function notify() {
    var all = localSessions.concat(appSessions)
    var blocked = 0, working = 0
    for (var k = 0; k < all.length; k++) {
      blocked += all[k].blocked || 0
      working += all[k].working || 0
    }
    demandBlocked = blocked
    demandWorking = working
    for (var h in hostSessions) all = all.concat(hostSessions[h] || [])
    updateAttention(all.concat(appHostSessions))
    changed()
  }

  // Sessions this machine answered with, kept apart from the remote ones so a
  // host that goes quiet does not take the local list down with it.
  property var localSessions: []

  property var hostNames: []

  property var hostSessions: ({})

  // Per host: "ok" when it answered with servers running, "empty" when it
  // answered with none, "down" when it did not answer, and "checking" until
  // the first answer after the menu opened.
  property var hostState: ({})

  // Why a host is "down", or that it has no herdr: host -> one line that names it.
  property var hostError: ({})

  // What is wrong with herdr.json, "" when nothing is.
  property string hostsFileError: ""

  property bool reachable: true

  // Whether each local list has answered at all, good or bad.
  property bool listed: false
  property bool appListed: false

  // This machine has no herdr; the desktop app and the hosts still work.
  property bool herdrMissing: false

  property string errorText: ""

  // Sessions the script left out of the list for size.
  property int hiddenSessions: 0

  // Bumped when the menu closes; a host poll started before that is stale.
  property int pollGen: 0

  // herdr-core and herdr-app, read through `hc events` (a subscription that
  // only says "something changed") and `herdr-sessions app-list`.
  property bool hcAvailable: true

  property bool appStale: false

  property bool appDirty: false

  property bool appSubLive: false

  property string appError: ""

  // `herdr-app status` errors (invalid layout, keys, settings or mod files):
  // shown on their own card line and in the tooltip, never on the badge.
  property var appErrors: []

  property int appErrorCount: 0

  property var appSessions: []

  property var appHostSessions: []

  property var appMachines: []

  property int appCoalesceMs: 250

  property int appWatchdogMs: 40000

  property int appBackoffMs: 2000

  property int appBackoffCur: 0

  property int appListRetries: 0

  // Bumped on a failed start and on every restart: an app-list that began
  // before then answers for a subscription that is gone, and is dropped.
  property int appGen: 0

  // Which agent spoke last, as agentKey(), and every agent that
  // was already asking when we last looked.
  //
  // Herdr plays a sound when an agent starts wanting something, and that
  // sound says only that it happened, not which of them it was. This is the
  // panel's answer to that: whoever turned blocked or done since the previous
  // refresh gets a dot that blinks, so the noise you just heard has a face.
  //
  // Worked out by comparing polls rather than by trusting a number in the
  // payload, because herdr's state_change_seq is documented as a sort field
  // and not as a clock, so whether it counts per server or per agent is not
  // something to build on. It is only used to break a tie when two agents
  // start asking within the same poll.
  property string attentionKey: ""

  // The blink lasts one minute from the moment it starts, so a herd that is
  // left alone does not blink all night.
  property bool blinkExpired: false

  property var wantingBefore: ({})

  // The first poll has nothing to compare against, so every agent that is
  // already waiting would look like it just spoke. That first answer only
  // sets the baseline: after a shell restart nothing blinks until something
  // actually changes, which is the honest thing for a signal that means
  // "this just happened".
  property bool attentionPrimed: false

  function refresh() {
    if (!active) return
    if (!listProc.running && !listProc.open) {
      listProc.command = [root.script, "list"]
      listProc.open = true
      listProc.running = true
    }
    // An edit to the app's own files is not an hc event, so an open surface
    // asks the app list on the poll too; it never queues behind a running one.
    if (anyOpen && !appListProc.running && !appListProc.open) appRunList()
    if (settingsMissing) settingsReload()
    // Other machines are asked only while the menu is open. The settle timer
    // after an action lands here too, and would otherwise start an ssh per
    // host behind a closed menu.
    if (!anyRemoteOpen) return
    if (hostsMissing) hostsReload()
    // One process per host, and a host whose last poll is still out is
    // skipped rather than queued: an unreachable one costs the script's full
    // 8s ceiling, which is longer than the poll interval.
    for (var i = 0; i < hostPolls.count; i++) {
      var poll = hostPolls.objectAt(i)
      if (poll && !poll.running) poll.start()
    }
  }

  // Both signals of a process (its stdout and its exit) come in either order.
  // Store each, and complete the run when the second one arrives.
  function storeResult(proc, which, value) {
    // After the last detach nothing that was still out is applied (P7).
    if (!active) return
    if (which === "out") { proc.out = value; proc.gotOut = true }
    else { proc.code = value; proc.gotExit = true }
    if (!proc.gotOut || !proc.gotExit) return
    finishRun(proc, proc.out, proc.code)
  }

  // Quickshell reports a command that could not start only by `running`
  // going false, with neither stdout nor an exit: complete that run once, as
  // a failure, or whatever waits on it waits for good. An exit already in means
  // it did start, and its output is still to come.
  function startFailed(proc) {
    if (!proc.open || proc.gotExit) return
    finishRun(proc, JSON.stringify({ ok: false, error: "could not start herdr-sessions" }), -1)
  }

  function finishRun(proc, out, code) {
    proc.open = false
    proc.gotOut = false
    proc.gotExit = false
    complete(proc.kind, out, code, proc)
    // A poll asked for again while it was still exiting starts over now.
    if (proc.restartPending === true) {
      proc.restartPending = false
      if (active && anyRemoteOpen) proc.start()
    }
  }

  // One completion per poll run; action and kill results arrive in onResult().
  function complete(kind, out, code, proc) {
    if (kind === "list") { applyPayload(out, code); return }
    if (kind === "applist") {
      applyAppList(out, code, proc.gen, proc.remote === true && proc.remoteGen === remoteGen)
      return
    }
    if (kind === "host") {
      if (proc.gen !== pollGen) return
      applyHostPayload(proc.modelData, out, code)
      return
    }
  }

  // What a host's dot says: it answered and something is running, it answered
  // with nothing running, or it did not answer at all.
  function stateOfHost(host) {
    if (!host) return "ok"
    return hostState[host] || "checking"
  }

  // The script names the host in what it says; anything else gets the name here.
  function hostReason(host, data, code) {
    var said = data && data.ok === false && typeof data.error === "string" ? data.error : ""
    if (said !== "") {
      var names = said === "unexpected output from " + host
        || [": ", " timed out", " is unreachable", " answered with"].some(function (s) { return said.indexOf(host + s) === 0 })
      return names ? said : host + ": " + said
    }
    return code > 0 ? host + ": herdr-sessions exited with code " + code : "unexpected output from " + host
  }

  function applyHostPayload(host, text, code) {
    // An answer that lands after the menu closed is dropped: the dots and the
    // title are not on screen, and the next open asks again.
    if (!anyRemoteOpen) return
    // New objects every time: assigning the same object back is not a change
    // to QML, and the title line would keep the state from before it answered.
    var next = {}, state = {}, errors = {}, key
    for (key in hostSessions) next[key] = hostSessions[key]
    for (key in hostState) state[key] = hostState[key]
    for (key in hostError) if (key !== host) errors[key] = hostError[key]
    var data = null
    try { data = JSON.parse(text) } catch (e) { data = null }
    if (data && data.ok === true && !(code > 0) && Array.isArray(data.sessions)) {
      // Only this machine's app-list makes desktop-app rows, whose keys act here.
      // Empty rather than deleted, so a `__proto__` in the row cannot supply one.
      next[host] = data.sessions.map(function (s) {
        return Object.assign({}, s, { host: host, kind: "" })
      })
      state[host] = data.sessions.some(function (s) { return s.running }) ? "ok" : "empty"
      if (data.missing === true) errors[host] = host + ": herdr is not installed"
    } else {
      next[host] = []
      state[host] = "down"
      errors[host] = hostReason(host, data, code)
    }
    hostSessions = next
    hostState = state
    hostError = errors
    notify()
  }

  function agentWants(status) {
    return status === "blocked" || status === "done"
  }

  // A session name is only unique on its own host, so every key the UI
  // matches rows by carries the host too.
  function sessionKey(session) {
    if (session.kind === "app") return "app\u0000" + (session.host || "") + "\u0000" + session.spaceId
    return (session.host || "") + "\u0000" + session.name
  }

  function agentKey(session, pane) {
    return sessionKey(session) + "\u0000" + String(pane)
  }

  // Everything that is asking for something right now, and which of those is
  // new since the previous poll. A tie inside one poll goes to the highest
  // state_change_seq, which is the best herdr can tell us; a tie there too
  // goes to nobody, because a dot that blinks on the wrong agent is worse
  // than one that does not blink at all.
  function updateAttention(sessionList) {
    var wantingNow = {}
    var freshest = null
    var tied = false
    for (var i = 0; i < sessionList.length; i++) {
      var session = sessionList[i]
      var agents = session.agentList || []
      for (var j = 0; j < agents.length; j++) {
        if (!root.agentWants(agents[j].status)) continue
        var key = root.agentKey(session, agents[j].pane)
        wantingNow[key] = true
        if (root.wantingBefore[key]) continue
        var seq = agents[j].seq || 0
        // App seqs are epoch ms and classic ones are herdr's counters: never
        // compared across. Within a scale the seq decides; across, classic wins.
        var app = session.kind === "app"
        if (freshest === null || (app !== freshest.app ? !app : seq > freshest.seq)) {
          freshest = { key: key, seq: seq, app: app }
          tied = false
        } else if (app === freshest.app && seq === freshest.seq) {
          tied = true
        }
      }
    }

    // An agent that stopped asking stops blinking, even if nobody took its
    // place: the blink is about a question still standing, not about history.
    if (root.attentionKey !== "" && !wantingNow[root.attentionKey])
      root.attentionKey = ""
    // Each new key starts an episode, which blinks for a minute.
    if (freshest !== null && root.attentionPrimed) {
      root.attentionKey = tied ? "" : freshest.key
      if (root.attentionKey !== "") {
        root.blinkExpired = false
        blinkTimer.restart()
      }
    }
    if (root.attentionKey === "") blinkTimer.stop()

    root.wantingBefore = wantingNow
    root.attentionPrimed = true
  }

  // ---- notifications ----

  // The last status and seq of every local agent, per source, and whether its
  // session was listed in full. null until a source's first good answer.
  property var alertKept: ({ list: null, app: null })

  // The agents that just started to want you. Both the status and the seq have
  // to move: herdr-app opening changes the status shown and nothing else. An
  // agent never seen counts only when its session was listed in full before.
  // `cut`: the answer left sessions out.
  function alertChanges(source, sessionList, cut) {
    var before = alertKept[source], agents = {}, full = {}, out = []
    // An unseen app terminal can come from the hidden rows of any space.
    var allFull = before !== null && Object.keys(before.full).every(function (k) { return before.full[k] })
    for (var i = 0; i < sessionList.length; i++) {
      var session = sessionList[i]
      if (session.host) continue
      var where = sessionKey(session)
      full[where] = session.readable !== false && !(session.hiddenAgents > 0)
      var list = session.agentList || []
      for (var j = 0; j < list.length; j++) {
        var status = list[j].status, seq = list[j].seq
        // An app terminal keeps its address when it moves to another space.
        var id = source === "app" ? String(list[j].pane) : agentKey(session, list[j].pane)
        agents[id] = { status: status, seq: seq, where: where }
        if (before === null) continue
        var was = before.agents[id]
        if (was ? was.status !== status && was.seq !== seq : before.full[where] === true && (source !== "app" || allFull))
          out.push({ status: status, title: list[j].title, session: session })
      }
    }
    for (var old in before ? before.agents : {}) {
      var place = before.agents[old].where
      if (agents[old] || full[place] === true || (full[place] === undefined && !cut)) continue
      agents[old] = before.agents[old]
      full[place] = false
    }
    var kept = { list: alertKept.list, app: alertKept.app }
    kept[source] = { agents: agents, full: full }
    alertKept = kept
    return out
  }

  // One answer, at most one notification. Kept up to date while they are off
  // too, so turning them on is quiet about what already waits.
  function alertFor(source, data) {
    if (data.demo === true) {
      alertKept = { list: null, app: null }
      return
    }
    var changes = alertChanges(source, data.sessions || [], data.hidden > 0)
    // Without a bar widget herdr is not asked while the menu is closed, and
    // half the alerts are worse than none.
    if (!anyLocalAttached || settings.notify === "off") return
    var text = alertText(changes.filter(function (c) {
      return c.status === "blocked" || (c.status === "done" && settings.notify === "all")
    }))
    // Not --body-text: Omarchy 4.6.3 does not have it (#60). alertText makes
    // the body safe to be read as markup, and never an option.
    if (text) Quickshell.execDetached(["omarchy-notification-send", "-u", "normal", "--app-name", "Herdr",
                                       text.summary, text.body])
  }

  function alertText(changes) {
    if (changes.length === 0) return null
    // Titles and spaces are anybody's text: no markup, and no address for the
    // desktop to make a link of.
    var name = function (s) {
      var words = Array.from(String(s).replace(/[\u0000-\u001f\u007f-\u009f\u2028\u2029]+/g, " "))
      return (words.length > 80 ? words.slice(0, 79).join("") + "\u2026" : words.join(""))
        .replace(/</g, "\u2039").replace(/>/g, "\u203a").replace(/&/g, "").replace(/:\/\//g, ":\u2215\u2215")
    }
    var agent = function (c) { return name(cleanTitle(c.title) || "an agent") }
    var asking = changes.filter(function (c) { return c.status === "blocked" })
    var done = changes.length - asking.length
    if (changes.length === 1) {
      return { summary: "Herdr: " + agent(changes[0]) + (done ? " is done" : " needs you"),
               body: "In " + name(sessionLabel(changes[0].session)) }
    }
    var parts = []
    if (asking.length > 0) parts.push(asking.length + (asking.length === 1 ? " agent needs you" : " agents need you"))
    if (done > 0) parts.push(done + (asking.length > 0 ? "" : " agents") + (done === 1 ? " is done" : " are done"))
    var lines = asking.concat(changes.filter(function (c) { return c.status !== "blocked" })).slice(0, 3)
      .map(function (c) { return "\u2022 " + agent(c) + " in " + name(sessionLabel(c.session)) })
    if (changes.length > 3) lines.push("and " + (changes.length - 3) + " more")
    return { summary: "Herdr: " + parts.join(", "), body: lines.join("\n") }
  }

  // "default" is herdr's own name for the shared session, and it reads as a
  // setting rather than a place. A numbered one is a Hyprland workspace,
  // which is worth saying out loud.
  function sessionLabel(session) {
    if (!session) return ""
    var label
    if (session.isDefault) label = "Shared session"
    else if (/^[0-9]+$/.test(session.name)) label = "Workspace " + session.name
    else label = session.name
    // Which machine it is on, said on the row itself rather than in a header
    // above a group: the rows are already sorted host by host, and a header
    // would have to live inside a delegate the bar panel shares.
    return session.host ? session.host + "  \u00b7  " + label : label
  }

  function cleanTitle(title) {
    var s = String(title || "").trim()
    // Only what herdr's spinners are made of, so a CJK or emoji title stays.
    var stripped = s.replace(/^[\u2800-\u28FF\u2500-\u257F\u2733\u273B\u25CF\u25D0\u25D3\u25D1\u25D2\u2022 ]+/, "").trim()
    return stripped !== "" ? stripped : s
  }

  Timer {
    id: blinkTimer
    interval: 60000
    onTriggered: root.blinkExpired = true
  }

  function appMachineState(host) {
    for (var i = 0; i < appMachines.length; i++)
      if (appMachines[i].name === host) return appMachines[i].state
    return ""
  }

  function appStart() {
    if (!active || !hcAvailable) return
    appGen++
    appSubProc.launched = true
    appSubProc.exited = false
    appSubProc.running = true
    appWatchdog.restart()
  }

  // Every line proves the subscription alive. Anything but a heartbeat means
  // "something changed", and only that; its fields are never read.
  function appLine(line) {
    if (!active) return
    appWatchdog.restart()
    appSubLive = true
    var msg
    try { msg = JSON.parse(line) } catch (e) { return }
    if (!msg || typeof msg !== "object") return
    for (var k in msg) if (msg[k] === "heartbeat") return
    appListRetries = 0
    appRetry.stop()
    if (appListProc.open) appDirty = true
    else if (!appCoalesce.running) appCoalesce.start()
  }

  function appRunList() {
    if (!active || !hcAvailable) return
    if (appListProc.running || appListProc.open) { appDirty = true; return }
    appListProc.gotOut = false
    appListProc.gotExit = false
    appListProc.open = true
    appListProc.gen = appGen
    // Other machines' app rows only while a remote surface is open (P5).
    appListProc.remote = anyRemoteOpen
    appListProc.remoteGen = remoteGen
    appListProc.command = anyRemoteOpen ? [root.script, "app-list", "--remote"] : [root.script, "app-list"]
    appListProc.running = true
  }

  // The subscription ended or went quiet: mark stale, retry after a longer wait.
  function appSubDown() {
    if (!active || !hcAvailable || appBackoff.running) return
    appWatchdog.stop()
    appCoalesce.stop()
    appRetry.stop()
    appListRetries = 0
    if (appSubProc.running) { appSubProc.launched = false; appSubProc.running = false }
    appSubLive = false
    appStale = true
    appBackoff.interval = nextBackoff()
    appBackoff.start()
  }

  function nextBackoff() {
    var wait = appBackoffCur > 0 ? appBackoffCur : appBackoffMs
    appBackoffCur = Math.min(wait * 2, 60000)
    return wait
  }

  function appSubExited() {
    if (!appSubProc.launched) return
    appSubProc.launched = false
    appSubProc.exited = true
    appSubDown()
  }

  // No hc to run: no rows, and no retry.
  function appSubStartFailed() {
    appSubProc.launched = false
    appWatchdog.stop()
    hcAvailable = false
    appGen++
    appRetry.stop()
    appStale = false
    appSessions = []
    appErrors = []
    appErrorCount = 0
    appHostSessions = []
    appMachines = []
    notify()
  }

  // `remoteReply`: this answer was asked with --remote, for a remote surface
  // that is still open since (remoteGen unchanged).
  function applyAppList(text, code, gen, remoteReply) {
    var data = null
    try { data = JSON.parse(text) } catch (e) { data = null }
    if (gen === appGen) appListed = true
    if (gen !== appGen) {
      // A stale answer changes nothing, but a change that came meanwhile still needs a run.
    } else if (data && data.ok === true && code === 0) {
      var rows = data.sessions || []
      appSessions = rows.filter(function (r) { return !r.host })
      appHostSessions = remoteReply === true && anyRemoteOpen ? rows.filter(function (r) { return r.host }) : []
      appMachines = data.machines || []
      appErrors = Array.isArray(data.appErrors)
        ? data.appErrors.filter(function (e) { return typeof e === "string" }) : []
      appErrorCount = typeof data.appErrorCount === "number" ? Math.max(data.appErrorCount, appErrors.length)
        : appErrors.length
      appError = ""
      if (appSubLive) appStale = false
      appListRetries = 0
      appRetry.stop()
      appBackoffCur = 0
      alertFor("app", data)
      notify()
    } else {
      appStale = true
      appError = data && data.error ? String(data.error)
        : code > 0 ? "herdr-sessions exited with code " + code : "unexpected output from herdr-sessions"
      // Heartbeats keep the watchdog quiet, so nothing else would ask again.
      // Two retries, then the stale mark waits for a real event or a restart.
      if (hcAvailable && appSubLive && !appRetry.running && appListRetries < 2) {
        appListRetries++
        appRetry.interval = nextBackoff()
        appRetry.start()
      }
    }
    if (appDirty) { appDirty = false; appRunList() }
  }

  function applyPayload(text, code) {
    listCompleted()
    listed = true
    herdrMissing = false
    try {
      var data = JSON.parse(text)
      reachable = data.ok === true && !(code > 0)
      errorText = data.error || (code > 0 ? "herdr-sessions exited with code " + code : "")
      if (!reachable) return
      herdrMissing = data.missing === true
      localSessions = data.sessions || []
      hiddenSessions = data.hidden || 0
      alertFor("list", data)
      notify()
    } catch (e) {
      reachable = false
      errorText = "unexpected output from herdr-sessions"
    }
  }

  // The poll rate: faster while the panel is open, and while anything can
  // change by itself. A done-only herd is waiting for you, not for herdr.
  function pollInterval() {
    if (anyOpen) return 3000
    var busy = demandBlocked > 0 || demandWorking > 0
    if (settings.refresh === "slow") return busy ? 15000 : 60000
    if (settings.refresh === "fast") return busy ? 2000 : 10000
    return busy ? 5000 : 20000
  }

  // A host list that changed drops what was kept for the hosts that left.
  function applyHosts(list) {
    var next = {}, state = {}, errors = {}
    for (var i = 0; i < list.length; i++) {
      if (hostError[list[i]] !== undefined) errors[list[i]] = hostError[list[i]]
      if (hostSessions[list[i]] !== undefined) next[list[i]] = hostSessions[list[i]]
      if (hostState[list[i]] !== undefined) state[list[i]] = hostState[list[i]]
    }
    hostNames = list
    hostSessions = next
    hostState = state
    hostError = errors
    notify()
  }

  // A missing file can't be watched, so an open menu's poll looks again.
  // Quickshell 0.3.2 ignores reload() during a read: a change then is queued.
  property bool hostsMissing: false
  property bool hostsReading: true
  property bool hostsReadAgain: false
  function hostsReload() {
    if (hostsReading) { hostsReadAgain = true; return }
    hostsReading = true
    hostsFile.reload()
  }
  function hostsLoaded(text) {
    hostsReading = false
    hostsMissing = text === null
    var parsed = parseHosts(text === null ? "" : text)
    hostsFileError = parsed.error
    applyHosts(parsed.hosts)
    // Not from here: the FileView ignores a reload() made in its own handler.
    if (hostsReadAgain) { hostsReadAgain = false; Qt.callLater(hostsReload) }
  }

  // The host list, watched so an edit applies without a restart. A missing or
  // unreadable file means this machine only.
  FileView {
    id: hostsFile
    path: Quickshell.env("HOME") + "/.config/omarchy/herdr.json"
    watchChanges: true
    printErrors: false
    onLoaded: root.hostsLoaded(text())
    onLoadFailed: root.hostsLoaded(null)
    onFileChanged: root.hostsReload()
  }

  // Shape-checked here as well as in the script: a name that is not a host
  // name is dropped rather than passed on, and counted: it is never repeated.
  // A name every object has ("constructor") would read as recorded state.
  function validHostName(name) {
    return typeof name === "string" && /^[A-Za-z0-9][A-Za-z0-9.-]{0,62}$/.test(name) && ({})[name] === undefined
  }

  function parseHosts(text) {
    if (text.trim() === "") return { hosts: [], error: "" }
    var data
    try { data = JSON.parse(text) } catch (e) {
      return { hosts: [], error: "herdr.json is not valid JSON" }
    }
    var list = data && typeof data === "object" && !Array.isArray(data) ? data.hosts : null
    if (list === undefined) return { hosts: [], error: "" }
    if (!Array.isArray(list)) return { hosts: [], error: "herdr.json: hosts must be a list" }
    var out = [], bad = 0
    for (var i = 0; i < list.length; i++) {
      if (!validHostName(list[i])) bad++
      else if (out.indexOf(list[i]) < 0) out.push(list[i])
    }
    return { hosts: out, error: bad === 0 ? ""
      : "herdr.json: " + bad + (bad === 1 ? " host name" : " host names") + " not accepted" }
  }

  // ---- settings ----

  // What each may be, the default first. Not in herdr.json: that one can be
  // managed by Nix, and a mistake in the hosts must not take these with it.
  readonly property var settingChoices: ({ notify: ["off", "blocked", "all"],
    refresh: ["normal", "slow", "fast"], motion: ["system", "off"] })
  property var settings: ({ notify: "off", refresh: "normal", motion: "system" })
  // The file as an object, so a save keeps the keys it does not know. null
  // when it is something else, which is never written over.
  property var settingsData: ({})
  property string settingsError: ""
  property string settingsSaveError: ""
  // The change on its way to the file; it counts once it is there.
  property var settingsPending: null
  property bool settingsMissing: false
  property bool settingsReading: true
  property bool settingsReadAgain: false

  // Style.reduceMotion follows the desktop; an older Omarchy has none.
  readonly property bool still: settings.motion === "off" || Style.reduceMotion === true

  function parseSettings(text) {
    var data = {}, values = {}, bad = []
    if (text !== null) {
      try { data = JSON.parse(text) } catch (e) { data = null }
      if (typeof data !== "object" || Array.isArray(data)) data = null
    }
    for (var key in settingChoices) {
      var value = data ? data[key] : undefined
      var known = settingChoices[key].indexOf(value) >= 0
      if (value !== undefined && !known) bad.push(key)
      values[key] = known ? value : settingChoices[key][0]
    }
    return { data: data, values: values, error: data === null ? "herdr-settings.json is not a JSON object"
      : bad.length > 0 ? "herdr-settings.json: unknown value for " + bad.join(", ") : "" }
  }

  // `unreadable`: there is a file, so it must not be written over.
  function applySettings(text, unreadable) {
    var parsed = parseSettings(text)
    if (unreadable) { parsed.data = null; parsed.error = "could not read herdr-settings.json" }
    settingsData = parsed.data
    settingsError = parsed.error
    settings = parsed.values
  }

  function settingsReload() {
    // Quickshell drops a read asked for during a save; one follows the save.
    if (settingsPending !== null) return
    if (settingsReading) { settingsReadAgain = true; return }
    settingsReading = true
    settingsFile.reload()
  }
  function settingsLoaded(text, unreadable) {
    settingsReading = false
    settingsMissing = text === null
    applySettings(text, unreadable === true)
    // Not from here: the FileView ignores a reload() made in its own handler.
    if (settingsReadAgain) { settingsReadAgain = false; Qt.callLater(settingsReload) }
  }

  // False when it did not start; settingsSaveError says why.
  function changeSetting(key, value) {
    if (settingsPending !== null || !Array.isArray(settingChoices[key]) || settingChoices[key].indexOf(value) < 0) return false
    settingsSaveError = ""
    // What is held now may be older than the file.
    if (settingsReading) {
      settingsSaveError = "still reading herdr-settings.json; press again"
      return false
    }
    if (settingsData === null) {
      settingsSaveError = settingsError + "; repair or delete it"
      return false
    }
    // A copy that keeps every key, also "__proto__".
    var next = JSON.parse(JSON.stringify(settingsData))
    next[key] = value
    settingsPending = JSON.stringify(next, null, 2) + "\n"
    settingsFile.setText(settingsPending)
    return true
  }
  function settingsSaved(ok) {
    var text = settingsPending
    settingsPending = null
    settingsReading = false
    Qt.callLater(settingsReload)
    if (!ok) { settingsSaveError = "could not write herdr-settings.json"; return }
    if (text !== null) applySettings(text)
  }

  FileView {
    id: settingsFile
    path: Quickshell.env("HOME") + "/.config/omarchy/herdr-settings.json"
    watchChanges: true
    printErrors: false
    onLoaded: root.settingsLoaded(text())
    onLoadFailed: function (error) { root.settingsLoaded(null, error !== FileViewError.FileNotFound) }
    onFileChanged: root.settingsReload()
    onSaved: root.settingsSaved(true)
    onSaveFailed: root.settingsSaved(false)
  }

  Instantiator {
    id: hostPolls
    model: root.anyRemoteAttached ? root.hostNames : []
    delegate: Process {
      id: hostProc
      required property string modelData
      property string kind: "host"
      property int gen: 0
      property bool restartPending: false
      property string out: ""
      property int code: 0
      property bool gotOut: false
      property bool gotExit: false
      property bool open: false
      function start() {
        gen = root.pollGen
        gotOut = false
        gotExit = false
        open = true
        command = [root.script, "--host", modelData, "list"]
        running = true
      }
      stdout: StdioCollector {
        onStreamFinished: root.storeResult(hostProc, "out", text)
      }
      onExited: function (exitCode) { root.storeResult(hostProc, "exit", exitCode) }
      onRunningChanged: if (!running) root.startFailed(hostProc)
    }
  }

  Process {
    id: listProc
    property string kind: "list"
    property string out: ""
    property int code: 0
    property bool gotOut: false
    property bool gotExit: false
    property bool open: false
    stdout: StdioCollector {
      onStreamFinished: root.storeResult(listProc, "out", text)
    }
    onExited: function (exitCode) { root.storeResult(listProc, "exit", exitCode) }
    onRunningChanged: if (!running) root.startFailed(listProc)
  }

  Process {
    id: appSubProc
    property bool launched: false
    property bool exited: false
    command: ["hc", "events", "--json"]
    stdout: SplitParser {
      onRead: function (line) { root.appLine(line) }
    }
    onExited: root.appSubExited()
    onRunningChanged: if (!running && launched && !exited) root.appSubStartFailed()
  }

  Process {
    id: appListProc
    property string kind: "applist"
    property int gen: 0
    property bool remote: false
    property int remoteGen: 0
    property string out: ""
    property int code: 0
    property bool gotOut: false
    property bool gotExit: false
    property bool open: false
    stdout: StdioCollector {
      onStreamFinished: root.storeResult(appListProc, "out", text)
    }
    onExited: function (exitCode) { root.storeResult(appListProc, "exit", exitCode) }
    onRunningChanged: if (!running) root.startFailed(appListProc)
  }

  // The first change line waits this long for its neighbours, and later ones
  // do not push it back, so a burst costs one app-list.
  Timer {
    id: appCoalesce
    interval: root.appCoalesceMs
    onTriggered: root.appRunList()
  }

  Timer {
    id: appWatchdog
    interval: root.appWatchdogMs
    onTriggered: root.appSubDown()
  }

  Timer {
    id: appRetry
    onTriggered: root.appRunList()
  }

  Timer {
    id: appBackoff
    onTriggered: root.appStart()
  }

  Timer {
    id: settleTimer
    interval: 400
    onTriggered: root.refresh()
  }

  // Polled rather than subscribed: herdr has an event socket, but one per
  // server, and the count in the bar is the sort of thing that can be a few
  // seconds old. Faster while the panel is open, because the agent states in
  // it are what you came to read, and faster while anything is live, because
  // that is the only time the badge colour can go stale on its own. Idle costs
  // one poll every twenty seconds and catches the moment you start something.
  Timer {
    interval: root.pollInterval()
    // While a bar is attached the badge stays current all the time. A surface
    // that reaches other machines polls only while it is open, so a machine
    // with only the menu asks nothing while it is closed.
    running: root.active && (root.anyLocalAttached || root.anyOpen)
    repeat: true
    triggeredOnStart: true
    onTriggered: root.refresh()
  }

  // One beat after an action, look again.
  function settle() { settleTimer.restart() }
}
