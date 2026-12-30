import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons

// Session state and actions for one surface that shows the herd; the polling
// lives in the shared HerdrStore. The bar widget and the menu each own one,
// and hand it to Card.qml as `panel`.
Item {
  id: root
  visible: false

  // The surface this model serves: it supplies whether it is open, whether it
  // is pinned, the bar-derived colours and font, and the card on screen.
  property var host: null

  readonly property bool opened: host ? host.opened === true : false
  readonly property bool pinned: host ? host.pinned === true : false
  readonly property bool pinnable: host ? host.pinnable !== false : true
  // How big the text is on every surface that shows the herd. Kept in a file
  // under the cache directory, so the bar panel and the menu agree and the
  // size outlives a shell restart.
  property real textScale: 1.0
  readonly property var activeCard: host ? host.activeCard : null
  readonly property color foreground: host ? host.foreground : Commons.Color.foreground
  readonly property color accent: host ? host.accent : Commons.Color.accent
  readonly property color urgent: host ? host.urgent : Commons.Color.urgent
  readonly property string fontFamily: host ? host.fontFamily : Style.font.family

  // Emitted once when an action started by run() or newSession() finishes.
  // Never for a kill, a list or a host poll.
  signal actionFinished(string action, bool ok)

  function close() { if (host) host.close() }
  // `fromKey` tells the pinned window the pin came from the keyboard, so it
  // takes focus at once instead of after the mouse-pin delay.
  function togglePin(fromKey) {
    if (host && typeof host.togglePin === "function") host.togglePin(fromKey === true)
  }

  // The script sits next to this file, so the plugin runs from wherever it
  // was installed without putting anything on $PATH.
  readonly property string script:
    Qt.resolvedUrl("bin/herdr-sessions").toString().replace(/^file:\/\//, "")

  readonly property string iconOpen: "\uF2D2"
  readonly property string iconTrash: "\uF1F8"
  // nf-md-skull, U+F068C. Written as its surrogate pair because a `\u`
  // escape takes exactly four hex digits, and this codepoint is past the
  // point where four is enough - `"\uF068C"` is a different glyph followed
  // by the letter C.
  readonly property string iconKill: "\uDB81\uDE8C"
  // nf-fa-thumb_tack, U+F08D.
  readonly property string iconPin: "\uF08D"

  // Omarchy themes carry a foreground, an accent and an urgent, and no green.
  // "Finished" is green everywhere there is a build, a test or a task list, and
  // borrowing the accent for it would leave a finished agent looking exactly
  // like a working one - which is the distinction this widget exists to draw.
  // So this one colour is picked rather than themed.
  //
  // Working is amber for the same reason, and because it used to borrow the
  // accent: on a theme whose accent is red or green, "busy" was indistinguish-
  // able from "needs you" or "finished" - the two the badge exists to separate.
  //
  // A theme that wants to say otherwise can, through `done` and `working`
  // under [herdr] in its shell.toml. The values go through the same
  // flatColor the shell uses for its own roles, so a role name like "accent"
  // or an eight-digit hex means what it means everywhere else, and a typo
  // lands on the fallback instead of on black.
  function themeColor(key, fallback) {
    var value = Commons.Color.pick(key, "")
    return value ? Commons.Color.flatColor(value, fallback) : fallback
  }
  readonly property color finished: themeColor("herdr.done", "#5FA46B")
  readonly property color working: themeColor("herdr.working", "#D6A84B")
  readonly property color workingForeground: themeColor("herdr.working", root.accent)

  // What is drawn and what the keys act on. With a filter on it is a part of
  // allSessions, which only totals and later look-ups of one row should read.
  property var sessions: []
  property var allSessions: []
  property string filterText: ""

  // Other machines, named in ~/.config/omarchy/herdr.json as
  // { "hosts": ["razer"] }. Only a surface that asks for them polls them: the
  // bar stays local, so an unreachable host can never slow the badge down.
  property bool remote: false
  property int runningCount: 0
  property int agentCount: 0
  property int blockedCount: 0
  property int doneCount: 0
  property int workingCount: 0
  // The three states that turn into each other without you touching anything.
  // They decide the badge's colour, and they decide how often it is worth
  // asking - an idle herd cannot change until you change it.
  readonly property bool badgeActive:
    blockedCount > 0 || doneCount > 0 || workingCount > 0
  // What the badge counts: the agents that want you.
  readonly property int needCount: blockedCount + doneCount
  // Why an action refused, as it said so itself. `errorText` is about the
  // list not arriving; this is about the one thing you just pressed, which
  // otherwise failed by leaving the row exactly where it was.
  property string actionError: ""
  property string ownerToken: ""
  readonly property var actionSlot: HerdrActions.slot(ownerToken, "action")
  readonly property var killSlot: HerdrActions.slot(ownerToken, "kill")
  readonly property string actionName: actionSlot ? actionSlot.meta.actionName || "" : ""
  readonly property bool actionDismiss: actionSlot ? actionSlot.meta.actionDismiss === true : false
  readonly property string killPendingKey: killSlot ? killSlot.meta.killPendingKey || "" : ""
  property int unreadableCount: 0
  // Session the script is currently acting on, as sessionKey(), so its row
  // can dim.
  readonly property string pendingKey: actionSlot ? actionSlot.meta.pendingKey || "" : ""
  // The session the confirm dialog is asking about, held while it is open,
  // and which of the two destructive actions it will run on Confirm.
  property var confirmTarget: null
  property string confirmAction: ""
  property bool confirmOpen: false
  // The agent an app kill is asking about, and the one a kill is running on,
  // so a `changed` reply can reopen the question with the new cascade.
  property var confirmAgent: null
  readonly property var killSessionRef: killSlot ? killSlot.meta.session || null : null
  readonly property var killAgentRef: killSlot ? killSlot.meta.agent || null : null

  // A failure mark for the bar badge: unconditional while stale, but never when
  // hc is absent (that case is silent by design).
  readonly property bool appMark: hcAvailable && appStale
  readonly property bool badgeShown: appMark || badgeActive

  // Whether the cursor has been put on the best row for this opening of the
  // panel. Without it every refresh would drag the cursor back there, three
  // seconds after you moved it.
  property bool cursorPlaced: false

  property int cursor: -1

  // Collected by the shared HerdrStore; read here under the names the surfaces use.
  readonly property var localSessions: HerdrStore.localSessions
  readonly property var hostNames: HerdrStore.hostNames
  readonly property var hostSessions: HerdrStore.hostSessions
  readonly property var hostState: HerdrStore.hostState
  readonly property var hostError: HerdrStore.hostError
  readonly property string hostsFileError: HerdrStore.hostsFileError
  readonly property bool reachable: HerdrStore.reachable
  readonly property bool listed: HerdrStore.listed
  readonly property bool appListed: HerdrStore.appListed
  readonly property bool herdrMissing: HerdrStore.herdrMissing
  readonly property string errorText: HerdrStore.errorText
  readonly property int hiddenSessions: HerdrStore.hiddenSessions
  readonly property int pollGen: HerdrStore.pollGen
  readonly property bool hcAvailable: HerdrStore.hcAvailable
  readonly property bool appStale: HerdrStore.appStale
  readonly property bool appDirty: HerdrStore.appDirty
  readonly property bool appSubLive: HerdrStore.appSubLive
  readonly property string appError: HerdrStore.appError
  readonly property var appErrors: HerdrStore.appErrors
  readonly property int appErrorCount: HerdrStore.appErrorCount
  readonly property var appSessions: HerdrStore.appSessions
  readonly property var appHostSessions: HerdrStore.appHostSessions
  readonly property var appMachines: HerdrStore.appMachines
  readonly property int appCoalesceMs: HerdrStore.appCoalesceMs
  readonly property int appWatchdogMs: HerdrStore.appWatchdogMs
  readonly property int appBackoffMs: HerdrStore.appBackoffMs
  readonly property int appBackoffCur: HerdrStore.appBackoffCur
  readonly property int appListRetries: HerdrStore.appListRetries
  readonly property int appGen: HerdrStore.appGen
  readonly property string attentionKey: HerdrStore.attentionKey
  readonly property bool blinkExpired: HerdrStore.blinkExpired
  readonly property var wantingBefore: HerdrStore.wantingBefore
  readonly property bool attentionPrimed: HerdrStore.attentionPrimed

  // Collection functions, forwarded so the surfaces and the model keep their names.
  function refresh() { return HerdrStore.refresh() }
  function storeResult(proc, which, value) { return HerdrStore.storeResult(proc, which, value) }
  function startFailed(proc) { return HerdrStore.startFailed(proc) }
  function finishRun(proc, out, code) { return HerdrStore.finishRun(proc, out, code) }
  function complete(kind, out, code, proc) { return HerdrStore.complete(kind, out, code, proc) }
  function stateOfHost(host) { return HerdrStore.stateOfHost(host) }
  function applyHostPayload(host, text, code) { return HerdrStore.applyHostPayload(host, text, code) }
  function agentWants(status) { return HerdrStore.agentWants(status) }
  function sessionKey(session) { return HerdrStore.sessionKey(session) }
  function agentKey(session, pane) { return HerdrStore.agentKey(session, pane) }
  function appMachineState(host) { return HerdrStore.appMachineState(host) }
  function appStart() { return HerdrStore.appStart() }
  function appLine(line) { return HerdrStore.appLine(line) }
  function appRunList() { return HerdrStore.appRunList() }
  function appSubDown() { return HerdrStore.appSubDown() }
  function nextBackoff() { return HerdrStore.nextBackoff() }
  function appSubExited() { return HerdrStore.appSubExited() }
  function appSubStartFailed() { return HerdrStore.appSubStartFailed() }
  function applyAppList(text, code, gen) { return HerdrStore.applyAppList(text, code, gen) }
  function applyPayload(text, code) { return HerdrStore.applyPayload(text, code) }
  function pollInterval() { return HerdrStore.pollInterval() }
  function applyHosts(list) { return HerdrStore.applyHosts(list) }
  function parseHosts(text) { return HerdrStore.parseHosts(text) }


  // Names come back from herdr and go straight back out as an argument. The
  // script checks them too; this is the near end of the same fence.
  function validName(name) {
    return /^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$/.test(String(name))
  }

  // Pane ids are herdr's own opaque handles - "w1:p2" - and travel back out
  // as an argument the same way names do.
  function validPane(pane) {
    return /^[A-Za-z0-9_][A-Za-z0-9_-]{0,31}:[A-Za-z0-9_-]{1,32}$/.test(String(pane))
  }

  // The same fence as valid_hc_address in the script.
  function validHcAddress(addr) {
    return /^([A-Za-z0-9][A-Za-z0-9._-]{0,31}\/)?t[0-9a-z]{1,9}$/.test(String(addr))
  }

  // Markup stripped rather than escaped: the bar tooltip is the shell's own
  // component, so `textFormat` there is not ours to set.
  function plain(s) {
    return String(s || "").replace(/[<>]/g, "")
  }






  readonly property string changedNotice: "the agents to end changed; press the key again"
  // What failed while a bar panel was closed, for its next opening; the menu's
  // is in HerdrActions, because the menu can be unloaded before that.
  property string pendingNotice: ""

  function onResult(kind, meta, result) {
    var action = kind === "kill" ? "kill" : meta.actionName
    var changed = kind === "kill" && result.changed && meta.session && meta.agent
    // Nobody sees an error or a dialog on a closed surface: keep it for the next opening.
    if (!opened && !result.ok) {
      if (remote) HerdrActions.keepForMenu(kind, meta, result)
      else pendingNotice = (pendingNotice ? pendingNotice + "; " : "") + (changed ? changedNotice : result.error)
      if (kind === "action") actionFinished(action, false)
      HerdrStore.settle()
      return
    }
    // The cascade moved since it was shown: ask again with the new one.
    if (changed) {
      confirmTarget = meta.session
      confirmAgent = Object.assign({}, meta.agent,
        { cascade: result.cascade, cascadeKey: result.cascadeKey })
      confirmAction = "appkill"
      confirmOpen = true
      actionError = ""
      if (activeCard) activeCard.beginConfirm()
      return
    }
    actionError = result.ok ? result.note : result.error
    if (kind === "action") {
      if (result.ok && meta.actionDismiss) dismiss()
      actionFinished(action, result.ok)
    }
    // A stopped server disappears from the list, and a freshly opened window
    // takes a moment to register its agents. One beat, then look again.
    HerdrStore.settle()
  }

  function claimActions() {
    var taken = HerdrActions.claimMenu()
    if (!taken.action && !taken.kill) return
    var errors = []
    for (var kind of ["action", "kill"]) {
      var item = taken[kind]
      if (!item) continue
      var message = kind === "kill" && item.result.changed && item.meta.session && item.meta.agent
        ? changedNotice
        : item.result.ok ? item.result.note : item.result.error
      if (message) errors.push(message)
    }
    // A silent success claimed while open must not wipe an error on screen.
    if (errors.length > 0) actionError = errors.join("; ")
    HerdrStore.settle()
    appRunList()
  }

  // Everything drawn, local first and then each host in the order the config
  // names them, with the counts taken over the lot so the title and the badge
  // describe what is on screen.
  function rebuild() {
    var all = localSessions.concat(appSessions)
    if (remote) {
      for (var i = 0; i < hostNames.length; i++) {
        var list = hostSessions[hostNames[i]] || []
        for (var j = 0; j < list.length; j++) all.push(list[j])
      }
      all = all.concat(appHostSessions)
    }
    // One row per key: the cursor, a confirmation and the list all look a row
    // up by it. herdr has no two alike, but a host could send them.
    var seen = ({})
    all = all.map(function (s) { return Object.assign({}, s, { rowId: "row " + sessionKey(s) }) })
      .filter(function (s) { return seen[s.rowId] ? false : (seen[s.rowId] = true) })

    // The cursor follows what it is on, not the number of the row: a refresh
    // that re-sorts the list must not move it onto a different session.
    var oldKey = cursor >= 0 ? rowKey(sessions, rowAt(cursor)) : ""
    var shown = filterRows(all, filterText)
    var rows = navRowsFor(shown)
    // Two agents herdr gave no pane share a key. Under a filter the one that is
    // left could be the other one.
    if (filterText !== "" && [allSessions, all].some(function (list) {
      return navRowsFor(list).filter(function (r) { return rowKey(list, r) === oldKey }).length > 1
    })) oldKey = ""
    var found = -1
    if (oldKey !== "")
      for (var r = 0; r < rows.length; r++)
        if (rowKey(shown, rows[r]) === oldKey) { found = r; break }

    var running = 0, agents = 0, blocked = 0, done = 0, working = 0, unreadable = 0
    for (var k = 0; k < all.length; k++) {
      var session = all[k]
      // App spaces are not herdr servers.
      if (session.running && session.kind !== "app") running++
      if (session.running && session.readable === false) unreadable++
      agents += session.agents || 0
      blocked += session.blocked || 0
      done += session.done || 0
      working += session.working || 0
    }

    allSessions = all
    sessions = shown
    runningCount = running
    agentCount = agents
    blockedCount = blocked
    doneCount = done
    workingCount = working
    unreadableCount = unreadable
    var moved = found >= 0 && found !== cursor
    if (found >= 0) cursor = found
    // Filtered out by a poll: select nothing, or the next key would act on
    // whichever row took its place.
    else if (filterText !== "") cursor = -1
    else if (cursor > rows.length - 1) cursor = rows.length - 1

    // Not placed while there is no row yet: the first may come from a host.
    if (opened && !cursorPlaced && rows.length > 0) {
      cursor = bestRow()
      cursorPlaced = true
      var row = rowAt(cursor)
      if (row) showRow(row.sessionIndex, row.agentIndex)
    } else if (moved && opened) {
      // Same row, new place: a re-sort must not leave it out of sight.
      var kept = rowAt(cursor)
      if (kept) showRow(kept.sessionIndex, kept.agentIndex)
    }
    syncExplain()
  }



  // The rows in which every word of the text occurs, anywhere and in any order.
  // A session keeps the agents that match, in a copy, and its own totals.
  function filterRows(all, text) {
    var words = text.toLowerCase().split(/\s+/).filter(function (w) { return w !== "" })
    if (words.length === 0) return all
    var has = function (parts) {
      var hay = parts.join("\n").toLowerCase()
      return words.every(function (w) { return hay.indexOf(w) >= 0 })
    }
    var out = []
    all.forEach(function (s) {
      var own = [s.host, sessionLabel(s), s.name].concat(s.projects || [],
        s.kind === "app" ? "desktop app" : "", s.running ? "" : "stopped")
      var agents = s.agentList || []
      if (agents.length === 0) { if (has(own)) out.push(s); return }
      var kept = agents.filter(function (a) {
        return has(own.concat(cleanTitle(a.title), agentPlace(a), a.status, agentNote(a.status, a.kind)))
      })
      if (kept.length === agents.length) out.push(s)
      else if (kept.length > 0) out.push(Object.assign({}, s, { agentList: kept }))
    })
    return out
  }

  // Typing keeps the selected row while it matches, and else takes the one that
  // wants the most.
  function setFilter(text) {
    if (text === filterText) return
    filterText = text
    rebuild()
    if (cursor < 0 && opened) cursor = bestRow()
    if (cursor < 0) return
    cursorPlaced = true
    var row = rowAt(cursor)
    if (row) showRow(row.sessionIndex, row.agentIndex)
  }

  // What the badge counts, in the order Tab visits them; 0 is not calling.
  function agentCalls(status) {
    return status === "blocked" ? 1 : status === "error" ? 2 : status === "done" ? 3 : 0
  }

  // "2 of 9", in rows the arrow keys walk, and who is calling from behind it.
  function filterNote(brief) {
    if (filterText.trim() === "") return ""
    var calling = function (list) {
      return list.reduce(function (n, s) {
        return n + (s.agentList || []).filter(function (a) { return agentCalls(a.status) > 0 }).length
      }, 0)
    }
    var hidden = calling(allSessions) - calling(sessions)
    var total = navRowsFor(allSessions).length
    if (brief) return navRows.length + "/" + total + (hidden > 0 ? " " + statusMark("blocked") + hidden : "")
    return navRows.length + " of " + total
      + (hidden > 0 ? " \u00b7 " + hidden + " hidden " + (hidden === 1 ? "needs you" : "need you") : "")
  }

  function hiddenByFilter(session) {
    var key = sessionKey(session)
    var count = function (list) {
      return list.reduce(function (n, s) { return sessionKey(s) === key ? n + (s.agentList || []).length : n }, 0)
    }
    return count(allSessions) - count(sessions)
  }

  // Starts the script for one action. Returns false, with the reason in
  // actionError, when it cannot start. Kill has its own slot; runs live in HerdrActions and outlive this model.
  function launch(action, host, name, extra, dismissOnSuccess) {
    var kind = action === "kill" ? "kill" : "action"
    var key = sessionKey({ host: host, name: name })
    var meta = kind === "kill" ? { killPendingKey: key }
      : { pendingKey: key, actionName: action, actionDismiss: dismissOnSuccess === true }
    var command = [root.script]
    if (host) command.push("--host", host)
    command.push(action, name)
    if (extra !== undefined && extra !== "") command.push(extra)
    if (HerdrActions.start(ownerToken, kind, command, meta)) return true
    actionError = "busy: " + (kind === "kill" ? "kill" : actionName) + " is still running"
    return false
  }

  function run(action, session, extra, dismissOnSuccess) {
    if (!session || session.kind === "app" || !validName(session.name)) return false
    return launch(action, session.host, session.name, extra, dismissOnSuccess)
  }

  // A dropdown is in the way of the window you just asked for, so acting from
  // one closes it. A pinned panel is not in the way of anything: you put it
  // where you wanted it, and a panel that vanishes every time you use it is a
  // panel you have to summon again to use twice.
  function dismiss() {
    if (!pinned) close()
  }

  // Focus the window this session is already showing, or open one.
  function openSession(session) {
    if (session && session.kind === "app") { focusAgent(session, (session.agentList || [])[0]); return }
    if (!session || !validName(session.name)) return
    run("open", session, undefined, true)
  }

  // One step further in than openSession: the agent's own pane is focused
  // inside the server before the window comes up, so the click lands on the
  // work you were reading rather than on wherever that session was left.
  //
  // Focusing is also what marks a finished agent as seen - herdr turns `done`
  // back into `idle` the moment its pane is targeted - so clicking the line
  // that says "done" is what clears it.
  //
  // A pane herdr has not named yet falls back to opening the session, which
  // is what the click would have done anyway.
  function focusAgent(session, agent) {
    if (!session || !agent) return
    if (session.kind === "app") {
      if (!validHcAddress(agent.pane) || appRowNotLive(session)) return
      appLaunch(["app-focus", agent.pane], "app-focus", true, sessionKey(session), false)
      return
    }
    if (!validPane(agent.pane)) { openSession(session); return }
    if (!validName(session.name)) return
    run("focus", session, agent.pane, true)
  }

  // Deleting throws away a session that is already stopped - its directory and
  // the state herdr kept in it - which is what clears it out of the list for
  // good. A running server is killed rather than deleted; the two never apply
  // to the same row. The shared session is herdr's own and is not deleted from
  // here at all.
  function removeSession(session) {
    if (!session || session.isDefault || session.running || hostUnchecked(session)) return
    run("delete", session)
  }

  // How a running server is ended here, and the only way: `herdr session stop`
  // asks over herdr's own socket, so a server too wedged to read that socket
  // never hears the request, and the button that sent it looked broken at
  // exactly the moment you needed it. Signalling the process works either way,
  // so there is no reason to keep both.
  //
  // The shared session is killed like any other. It wedges like any other.
  function killSession(session) {
    if (!session || !session.running || !validName(session.name) || hostUnchecked(session)) return
    run("kill", session)
  }

  // Both of these destroy something a keystroke away from the cursor, so both
  // stop to ask. Killing takes the server and everything running inside it
  // without asking anything to finish; deleting throws away the state herdr
  // kept for a stopped session. Neither can be taken back, and the two share
  // the destroy key, so a mistaken press lands on whichever the row offers.
  //
  // The dialog opens on Cancel rather than on the confirming side, which is
  // the shell's own default: a dialog that destroys something on a
  // reflexive Enter is worse than no dialog, because it trains the reflex.
  function askKill(session) {
    if (session && session.kind === "app") { askKillAgent(session); return }
    if (!session || !session.running || !validName(session.name) || hostUnchecked(session)) return
    ask(session, "kill")
  }

  function askDelete(session) {
    if (!session || session.kind === "app" || session.isDefault || session.running || hostUnchecked(session)) return
    ask(session, "delete")
  }

  // A host that has not answered since the menu opened shows rows from before,
  // or none: acting on them would be acting on a guess.
  function hostUnchecked(session) {
    if (!session.host) return false
    var state = stateOfHost(session.host)
    if (state !== "checking" && state !== "down") return false
    actionError = session.host + " not checked yet"
    return true
  }

  function ask(session, action) {
    confirmTarget = session
    confirmAction = action
    confirmOpen = true
    if (activeCard) activeCard.beginConfirm()
  }

  function closeConfirm() {
    confirmOpen = false
    confirmTarget = null
    confirmAgent = null
    confirmAction = ""
    if (activeCard) activeCard.endConfirm()
  }

  function confirmPending() {
    var target = confirmTarget
    var action = confirmAction
    var agent = confirmAgent
    closeConfirm()
    if (!target) return
    // The list may have changed while the dialog was open: act on what is
    // there now, and only if it is still what was asked about.
    var current = null
    var key = sessionKey(target)
    for (var i = 0; i < allSessions.length; i++)
      if (sessionKey(allSessions[i]) === key) current = allSessions[i]
    if (action === "appkill") {
      var live = current && agent && (current.agentList || []).some(function (a) { return a.pane === agent.pane })
      if (!live) { actionError = String(agent ? agent.pane : "agent") + " changed; nothing done"; return }
      appKill(current, agent)
      return
    }
    if (!current || (action === "kill" && !current.running)
        || (action === "delete" && current.running)) {
      actionError = sessionLabel(target) + " changed; nothing done"
      return
    }
    if (action === "kill") killSession(current)
    else if (action === "delete") removeSession(current)
  }

  function confirmMessage() {
    if (!confirmTarget) return ""
    if (confirmAction === "appkill" && confirmAgent) {
      var cascade = confirmAgent.cascade || []
      var msg = "End " + cleanTitle(confirmAgent.title) + " (" + confirmAgent.pane + ")?"
        + " It is not asked to finish first."
      if (cascade.length > 0)
        msg += " This also ends " + cascade.length + ": " + cascade.map(function (c) {
          return c.address + (c.title ? " " + cleanTitle(c.title) : "")
        }).join(", ") + "."
      return msg
    }
    if (confirmAction === "delete")
      return "Delete " + sessionLabel(confirmTarget)
        + "? Everything herdr kept for this session goes with it."
    var hidden = hiddenByFilter(confirmTarget)
    return "Kill the server for " + sessionLabel(confirmTarget)
      + "? Nothing running inside it is asked to stop first."
      + (hidden > 0 ? " The filter hides " + hidden + " of its agents." : "")
  }

  // What the arrow keys walk: the agents, in the order they are drawn, not the
  // servers holding them. A server is a place, an agent is the work, and the
  // work is what you came to reach.
  //
  // A session with no agents still gets a row of its own, or a stopped session
  // and an empty server would drop out of the keyboard entirely and there
  // would be no way to open or delete one without the mouse.
  readonly property var navRows: navRowsFor(sessions)

  function navRowsFor(all) {
    var rows = []
    for (var i = 0; i < all.length; i++) {
      var agents = all[i].agentList || []
      if (agents.length === 0) {
        rows.push({ sessionIndex: i, agentIndex: -1 })
        continue
      }
      for (var j = 0; j < agents.length; j++)
        rows.push({ sessionIndex: i, agentIndex: j })
    }
    return rows
  }

  // What a row is, independent of where it sits: an agent by its pane, a
  // session with no agents by its name.
  function rowKey(list, row) {
    var session = row ? list[row.sessionIndex] : null
    if (!session) return ""
    if (row.agentIndex < 0) return sessionKey(session) + "\u0000"
    var agent = (session.agentList || [])[row.agentIndex]
    return agent ? agentKey(session, agent.pane) : ""
  }

  function rowAt(index) {
    if (index < 0 || index >= navRows.length) return null
    return navRows[index]
  }

  function sessionAt(index) {
    var row = rowAt(index)
    return row ? sessions[row.sessionIndex] : null
  }

  function agentAt(index) {
    var row = rowAt(index)
    if (!row || row.agentIndex < 0) return null
    // A binding can run between a shorter list and its rows.
    var session = sessions[row.sessionIndex]
    return session ? (session.agentList || [])[row.agentIndex] || null : null
  }

  // How loudly an agent is asking, lowest number first: the order Tab visits
  // them in. Used to pick where the cursor starts.
  function attentionRank(status) {
    if (status === "blocked") return 0
    if (status === "error") return 1
    if (status === "done") return 2
    if (status === "working") return 3
    if (status === "idle") return 4
    return 5
  }

  // Opening the panel puts the cursor on the agent that wants the most, not on
  // the first row: the reason you opened it is almost never the top of the
  // list. Ties go to whoever is drawn first, which is herdr's own order.
  function bestRow() {
    var best = -1
    var bestRank = 99
    for (var i = 0; i < navRows.length; i++) {
      var agent = agentAt(i)
      if (!agent) continue
      var rank = attentionRank(agent.status)
      if (rank < bestRank) { bestRank = rank; best = i }
    }
    return best >= 0 ? best : (navRows.length > 0 ? 0 : -1)
  }

  function moveCursor(delta) {
    if (navRows.length === 0) return
    cursorPlaced = true
    var next = cursor < 0 ? (delta > 0 ? 0 : navRows.length - 1) : cursor + delta
    if (next < 0) next = 0
    if (next > navRows.length - 1) next = navRows.length - 1
    cursor = next
    var row = rowAt(next)
    if (row) showRow(row.sessionIndex, row.agentIndex)
  }

  // To the next agent that needs you, or the previous one: blocked first, then
  // errors, then done, each as drawn. From any other row, to the first or last.
  function jumpCursor(direction) {
    var stops = navRows.map(function (r, i) { return i }).filter(function (i) { return agentCalls(agentAt(i) && agentAt(i).status) > 0 })
    if (stops.length === 0) return
    stops.sort(function (a, b) { return agentCalls(agentAt(a).status) - agentCalls(agentAt(b).status) || a - b })
    var at = stops.indexOf(cursor)
    cursor = at < 0 ? stops[direction > 0 ? 0 : stops.length - 1]
      : stops[(at + direction + stops.length) % stops.length]
    cursorPlaced = true
    var row = rowAt(cursor)
    if (row) showRow(row.sessionIndex, row.agentIndex)
  }

  function showRow(sessionIndex, agentIndex) {
    if (activeCard) activeCard.showRow(sessionIndex, agentIndex)
  }

  // Enter goes as deep as the cursor is: onto the agent when it is on one, and
  // onto the session when the row is a session with nothing in it.
  function activateCursor() {
    var session = sessionAt(cursor)
    if (!session) return
    var agent = agentAt(cursor)
    if (agent) focusAgent(session, agent)
    else openSession(session)
  }

  // Which nav row a given agent is, so a delegate can tell whether the cursor
  // is on it without knowing anything about the flattening above.
  function cursorOnAgent(sessionIndex, agentIndex) {
    var row = rowAt(cursor)
    return row !== null && row.sessionIndex === sessionIndex
      && row.agentIndex === agentIndex
  }

  // The mouse moves the same cursor the keys do, so leaving the mouse and
  // reaching for the arrows carries on from where you were pointing.
  function cursorToAgent(sessionIndex, agentIndex) {
    cursorPlaced = true
    for (var i = 0; i < navRows.length; i++)
      if (navRows[i].sessionIndex === sessionIndex && navRows[i].agentIndex === agentIndex) {
        cursor = i
        return
      }
  }

  function cursorToSession(sessionIndex) {
    cursorPlaced = true
    for (var i = 0; i < navRows.length; i++)
      if (navRows[i].sessionIndex === sessionIndex) {
        cursor = i
        return
      }
  }

  function cursorOnSession(sessionIndex) {
    var row = rowAt(cursor)
    return row !== null && row.sessionIndex === sessionIndex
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

  // What a host that did not fail is doing, in words.
  function hostWord(host) {
    var state = stateOfHost(host)
    if (state === "checking") return "checking"
    if (hostError[host]) return hostError[host].replace(host + ": ", "")
    return state === "ok" ? "running" : "nothing running"
  }

  // The hosts under the title, in the menu only: one text for those that
  // answered or still may, then a line for each failure. Never more than three
  // of those, so a list of dead hosts cannot push the sessions away.
  function hostLines() {
    if (!remote) return []
    var fine = [], bad = []
    for (var i = 0; i < hostNames.length; i++) {
      var host = hostNames[i], state = stateOfHost(host)
      if (state === "down") bad.push({ text: "\u2715 " + (hostError[host] || host + " did not answer"), bad: true })
      else fine.push((state === "ok" ? "\u25cf " : state === "empty" ? "\u25cb " : "\u2026 ") + host + " " + hostWord(host))
    }
    var lines = fine.length > 0 ? [{ text: fine.join("   "), bad: false }] : []
    var more = bad.length - 3
    if (more > 0) bad = bad.slice(0, 3).concat([{ bad: true,
      text: "and " + more + (more === 1 ? " more host" : " more hosts") + " did not answer" }])
    return lines.concat(bad)
  }

  // The same for a screen reader: every host and reason, no marks.
  function hostsSpoken() {
    if (!remote) return ""
    return hostNames.map(function (h) {
      return stateOfHost(h) === "down" ? hostError[h] || h + " did not answer" : h + " " + hostWord(h)
    }).join(", ")
  }

  // Why there is nothing in the list. Hosts count in the menu only: the bar
  // panel never asks them. "" when the error line already says it.
  function emptyText() {
    if (allSessions.length > 0) return "Nothing matches. Esc clears the filter."
    if (!reachable) return ""
    if (!listed || (herdrMissing && hcAvailable && !appListed)) return "Looking for sessions\u2026"
    var hosts = remote ? hostNames : []
    var waiting = hosts.filter(function (h) { return stateOfHost(h) === "checking" })
    if (waiting.length > 0) return "Waiting for " + waiting.slice(0, 3).join(", ")
      + (waiting.length > 3 ? " and " + (waiting.length - 3) + " more" : "") + "\u2026"
    if (hosts.some(function (h) { return stateOfHost(h) === "down" }))
      return "No sessions found. Some hosts did not answer."
    if (herdrMissing) {
      if (hcAvailable) return appError !== "" ? "" : "No agents in the desktop app."
      return hosts.length > 0 ? "No sessions on your hosts. herdr is not installed here."
        : "herdr is not installed on this machine."
    }
    return remote ? "No herdr sessions. Press n to start one." : "No herdr sessions."
  }

  // Asked for by a key in the card, answered by whichever surface can show an
  // input. The bar panel does not connect it, so `n` does nothing there.
  signal newSessionRequested()
  function requestNew() {
    var session = sessionAt(cursor)
    if (appRowNotLive(session)) return
    newSessionRequested()
  }

  // The same arrangement for `a`: only when the cursor is on an agent, since a
  // prompt goes to one pane and a bare session has none to receive it.
  signal promptRequested()
  function requestPrompt() {
    if (!agentAt(cursor) || appRowNotLive(sessionAt(cursor))) return
    promptRequested()
  }

  // For `m`: only the menu connects it, because only the menu shows other hosts.
  signal hostsRequested()

  // An agent in the middle of something, or one herdr cannot read. Typing into
  // it interleaves with its own output, so the menu asks before sending.
  function agentBusy(status) {
    return status === "working" || status === "blocked" || status === "unknown" || status === "error"
  }

  // Create on the host the cursor is on, so `n` while reading razer's
  // sessions makes one on razer.
  function hostAtCursor() {
    var session = sessionAt(cursor)
    return session && session.host ? String(session.host) : ""
  }

  function newSession(host, name, dir) {
    if (!validName(name)) {
      actionError = "not a valid session name"
      return false
    }
    return launch("new", host, name, dir, false)
  }

  // A stopped session names what it is holding rather than only saying it is
  // down: herdr keeps the layout in session.json, so the workspaces and the
  // directories they were opened in survive the server. That is the difference
  // between a session worth starting back up and a name left over from an
  // afternoon, and it is not visible from the word "stopped".
  // Only where the agent lines are not already saying it. A running session
  // with agents in it now names its workspaces one per agent, next to the work
  // going on there, so repeating the merged list above them is the same words
  // twice with less meaning.
  function subtitleFor(session) {
    if (!session) return ""
    if (session.kind === "app")
      return appRowStale(session) ? "not live"
        : "desktop app" + (session.host ? "  \u00b7  " + session.host : "")
    if (session.running && (session.agentList || []).length > 0) return ""
    var projects = session.projects || []
    if (projects.length > 0) return projects.join("  ·  ")
    return session.running ? "no workspaces yet" : "nothing saved"
  }

  // "stopped" belongs in the right-hand column with the agent counts and the
  // agent states, not in the subtitle: that column is where the panel says
  // what something is doing, and a stopped server is doing nothing.
  function countLabel(session) {
    if (!session) return ""
    if (!session.running) return "stopped"
    if (session.readable === false) return "unreadable"
    var n = session.agents || 0
    if (n === 0) return "no agents"
    var label = n === 1 ? "1 agent" : n + " agents"
    var hidden = session.hiddenAgents || 0
    return hidden > 0 ? label + " (" + hidden + " not shown)" : label
  }

  // The one word worth colouring: blocked means an agent is waiting on you,
  // working means it is busy. Anything else is quiet and says nothing.
  // Waiting beats finished beats busy, everywhere a state has to be reduced
  // to one thing: a question on screen outranks work that has already ended,
  // and both outrank an agent that is simply busy.
  // The one word that says what a count of agents is doing: `c` is anything
  // with blocked, done and working counts - a session, or the herd's totals.
  function priority(c) {
    if (!c) return "idle"
    if ((c.blocked || 0) > 0) return "blocked"
    if ((c.done || 0) > 0) return "done"
    if ((c.working || 0) > 0) return "working"
    return "idle"
  }

  function noteLabel(session) {
    if (!session || !session.running) return ""
    var p = priority(session)
    if (p === "blocked") return session.blocked + " needs you"
    if (p === "done") return session.done + " done"
    if (p === "working") return session.working + " working"
    return ""
  }

  // Herdr puts a spinner glyph in front of a title while its agent is working,
  // so the same task moves left and right as it ticks over. Dropping any run
  // of leading symbols keeps the titles in one column; the status dot beside
  // them says the same thing without moving.
  function cleanTitle(title) {
    var s = String(title || "").trim()
    // Only what herdr's spinners are made of, so a CJK or emoji title stays.
    var stripped = s.replace(/^[\u2800-\u28FF\u2500-\u257F\u2733\u273B\u25CF\u25D0\u25D3\u25D1\u25D2\u2022 ]+/, "").trim()
    return stripped !== "" ? stripped : s
  }

  // Every agent, however many there are and wherever herdr keeps them: a pane
  // in a second tab counts the same as one sitting in front of you, and an
  // agent summarised as "+1 more" is exactly the one you would have wanted to
  // read. The list scrolls when it has to; that is what the card's height cap
  // is for.
  function agentsOf(session) {
    if (!session) return []
    return session.agentList || []
  }

  // The address of the work: the workspace it sits in, then the tab inside
  // that workspace. Either half can be empty - herdr only hands back a label
  // a tab or workspace was given - so the line is whichever parts exist, and
  // nothing at all when neither does.
  function agentPlace(agent) {
    if (!agent) return ""
    var parts = []
    if (agent.workspace) parts.push(agent.workspace)
    if (agent.tab) parts.push(agent.tab)
    return parts.join("  ·  ")
  }

  // The state as a shape, for whoever cannot tell the colours apart.
  function statusMark(status) {
    if (status === "blocked") return "\u25b2"
    if (status === "error") return "\u2715"
    if (status === "done") return "\u2713"
    if (status === "working") return "\u25cf"
    if (status === "idle") return "\u25cb"
    return "?"
  }

  function sessionMark(session) {
    return session && session.running ? statusMark(priority(session)) : "\u2013"
  }

  function agentColor(status) {
    if (status === "blocked") return root.urgent
    if (status === "done") return root.finished
    if (status === "working") return root.workingForeground
    if (status === "error") return root.urgent
    return Qt.alpha(root.foreground, 0.78)
  }

  // Every agent says what it is doing, in herdr's own terms: `blocked` is an
  // approval or a question on screen, `done` is work that finished while you
  // were looking elsewhere, `idle` is a prompt waiting for you to type - which
  // reads better as "ready", because "idle" sounds like a problem and it is
  // the ordinary resting state.
  //
  // These run down the right edge in one column, so the question is not "which
  // line has a label" but "what does that column say" - one glance instead of
  // a scan. Two of them are still news and two are not, and that is carried by
  // weight and colour rather than by leaving a word out: the ones that want
  // something are bold and coloured, the rest are quiet grey.
  function agentNote(status, kind) {
    if (status === "error") return "error"
    if (status === "blocked") return kind ? "needs you: " + kind : "needs you"
    if (status === "done") return "done"
    if (status === "working") return "working"
    if (status === "idle") return "ready"
    return "unknown"
  }


  function noteColor(session) {
    if (!session) return root.foreground
    var p = priority(session)
    if (p === "blocked") return root.urgent
    if (p === "done") return root.finished
    return root.workingForeground
  }

  function statusColor(session) {
    if (!session || !session.running) return Qt.alpha(root.foreground, 0.62)
    var p = priority(session)
    if (p === "blocked") return root.urgent
    if (p === "done") return root.finished
    if (p === "working") return root.workingForeground
    return Qt.alpha(root.foreground, 0.82)
  }

  function badgeColor() {
    if (appMark) return root.urgent
    var p = priority({ blocked: blockedCount, done: doneCount, working: workingCount })
    if (p === "blocked") return root.urgent
    if (p === "done") return root.finished
    return root.working
  }

  function titleText() {
    var s = runningCount === 1 ? " server" : " servers"
    var a = agentCount === 1 ? " agent" : " agents"
    return "Herdr (" + runningCount + s + ", " + agentCount + a + ")"
  }

  // The bar shows a bare number, which says nothing about what it counts. The
  // tooltip is where that gets spelled out, and where a herd that wants
  // something says so before the panel is even open.
  // One line under the title, most specific first: what you just pressed, then
  // the list failing, then the desktop app failing, then what was left out,
  // then a mistake in herdr.json. Hosts have lines of their own.
  function errorLine() {
    if (actionError !== "") return actionError
    if (errorText !== "") return errorText
    if (appError !== "") return appError
    if (!reachable) return "Could not reach herdr."
    var file = remote ? hostsFileError : ""
    if (hiddenSessions === 0) return file
    return hiddenSessions + " sessions not shown" + (file !== "" ? "; " + file : "")
  }

  function appConfigLine() {
    if (appErrorCount <= 0 || appErrors.length === 0) return ""
    var more = appErrorCount - 1
    return "Herdr app config: " + appErrors[0] + (more > 0 ? " (+" + more + " more)" : "")
  }

  // Every part that is not zero, and the failures: the classic list failing
  // is said next to the app counts, which stay true while it fails.
  function tooltipText() {
    var parts = []
    if (!reachable) parts.push(errorText || "could not reach herdr")
    if (runningCount > 0) parts.push(runningCount + (runningCount === 1 ? " herdr server" : " herdr servers"))
    if (agentCount > 0) parts.push(agentCount + (agentCount === 1 ? " agent" : " agents"))
    if (blockedCount > 0) parts.push(blockedCount + " waiting on you")
    if (doneCount > 0) parts.push(doneCount + " finished")
    if (workingCount > 0) parts.push(workingCount + " working")
    if (unreadableCount > 0) parts.push(unreadableCount + " unreadable")
    if (appStale) parts.push("herdr-core not reachable")
    if (appErrorCount > 0 && appErrors.length > 0)
      parts.push("Herdr app: " + appErrorCount + (appErrorCount === 1 ? " config error: " : " config errors: ") + appErrors[0])
    if (parts.length === 0) return "Herdr: no sessions"
    return reachable ? parts.join(", ") : "Herdr: " + parts.join(", ")
  }




  function blinking(session, agent) {
    if (!agent || root.attentionKey === "" || root.blinkExpired) return false
    return root.agentKey(session, agent.pane) === root.attentionKey
  }


  // ---- text size ----

  // A read is in flight from start; a change during one is read after it.
  property bool textReading: true
  property bool textReadAgain: false
  property bool textMissing: false
  readonly property string textScalePath:
    (Quickshell.env("XDG_CACHE_HOME") || (Quickshell.env("HOME") + "/.cache"))
    + "/omarchy-herdr/text-scale"

  // Steps of a tenth between 0.8 and 1.6, rounded so twenty presses do not
  // drift. Only a key press writes the file: a load never does, so two
  // surfaces cannot feed each other.
  function setTextScale(value) {
    var v = Math.round(Math.max(0.8, Math.min(1.6, value)) * 10) / 10
    textScale = v
    textFile.setText(String(v))
  }
  function textBigger() { setTextScale(textScale + 0.1) }
  function textSmaller() { setTextScale(textScale - 0.1) }
  function textReset() { setTextScale(1.0) }

  // Anything that is not a number in range leaves the size as it is.
  function textFileChanged() {
    if (textReading) { textReadAgain = true; return }
    textReading = true
    textFile.reload()
  }
  function textFileLoaded(text) {
    textReading = false
    // A file that isn't there yet can't be watched; each poll looks again.
    textMissing = text === null
    if (text !== null) applyTextScale(text)
    // Not from here: the FileView ignores a reload() made in its own handler.
    if (textReadAgain) { textReadAgain = false; Qt.callLater(textFileChanged) }
  }

  function applyTextScale(text) {
    var t = String(text).trim()
    var v = t === "" ? NaN : Number(t)
    if (isFinite(v) && v >= 0.8 && v <= 1.6) textScale = Math.round(v * 10) / 10
  }

  // The file is the one source of truth, watched so a change on another
  // surface lands here. A failed write keeps the size for this session.
  FileView {
    id: textFile
    path: root.textScalePath
    watchChanges: true
    printErrors: false
    // Quickshell 0.3.2 ignores reload() while a read is in flight, so a
    // change that lands during a read is queued and read once it finishes.
    onLoaded: root.textFileLoaded(text())
    onLoadFailed: root.textFileLoaded(null)
    onFileChanged: root.textFileChanged()
  }

  // ---- herdr-core and herdr-app ----------------------------------------


  // Not live: the subscription is down or the last read failed, or the row's
  // machine is not connected. Nothing is acted on a row in that state.
  function appRowStale(session) {
    if (!session || session.kind !== "app") return false
    return !hcAvailable || appStale || (session.host ? appMachineState(session.host) !== "connected" : false)
  }

  function appRowNotLive(session) {
    if (!appRowStale(session)) return false
    actionError = (session.host || "desktop app") + " is not live"
    return true
  }

  // Action and kill use separate slots so neither blocks the other.
  function appLaunch(command, label, dismissOnSuccess, key, killing, refs) {
    var kind = killing ? "kill" : "action"
    var meta = killing ? { killPendingKey: key, session: refs.session, agent: refs.agent }
      : { pendingKey: key, actionName: label, actionDismiss: dismissOnSuccess === true }
    if (HerdrActions.start(ownerToken, kind, [root.script].concat(command), meta)) return true
    actionError = "busy: " + (killing ? "kill" : actionName) + " is still running"
    return false
  }

  function requestInterrupt() {
    var session = sessionAt(cursor), agent = agentAt(cursor)
    if (!session || !agent || session.kind !== "app" || !validHcAddress(agent.pane)) return
    if (appRowNotLive(session)) return
    appLaunch(["app-interrupt", agent.pane], "app-interrupt", false, sessionKey(session), false)
  }

  // `w`: why herdr thinks the agent under the cursor is in its state. Each
  // surface keeps its own answer, and nothing runs until it is asked for.
  property string explainKey: ""
  property string explainText: ""
  property bool explainPending: false
  property int explainGen: 0
  property var explainRun: null
  // The same block holds a peek (`v`): the agent's screen, and when it was read.
  property bool explainPeek: false
  property string peekNote: ""

  function requestExplain() {
    var session = sessionAt(cursor), agent = agentAt(cursor)
    if (!session || !agent || session.kind === "app") return
    if (!validName(session.name) || !validPane(agent.pane)) return
    var key = agentKey(session, agent.pane)
    var same = key === explainKey && !explainPeek
    hideExplain()
    if (same) return
    explainText = "explaining\u2026"
    var command = [root.script]
    if (session.host) command.push("--host", session.host)
    command.push("explain", session.name, agent.pane)
    startExplain(key, command)
  }

  // The end of the agent's screen, read once per press. Unlike focusing the
  // agent, this leaves a finished one marked as finished.
  function requestPeek() {
    var session = sessionAt(cursor), agent = agentAt(cursor)
    if (!session || !agent) return
    var command = [root.script]
    if (session.kind === "app") {
      if (!validHcAddress(agent.pane) || appRowNotLive(session)) return
      command.push("app-peek", agent.pane)
    } else {
      if (!validName(session.name) || !validPane(agent.pane)) return
      if (session.host) command.push("--host", session.host)
      command.push("peek", session.name, agent.pane)
    }
    var key = agentKey(session, agent.pane)
    // Reading again leaves the old text and its time up until the answer is in.
    if (key !== explainKey || !explainPeek) {
      hideExplain()
      explainPeek = true
      peekNote = "reading\u2026"
    }
    startExplain(key, command)
  }

  function startExplain(key, command) {
    stopExplainRun()
    explainKey = key
    explainPending = true
    explainRun = explainRunner.createObject(root, { gen: explainGen, key: key, command: command })
    explainRun.running = true
  }

  // A run completes once both its output and its exit are in, in either order.
  function explainStore(run, which, value) {
    if (run.done) return
    if (which === "out") { run.out = value; run.gotOut = true }
    else { run.code = value; run.gotExit = true }
    if (run.gotOut && run.gotExit) endExplainRun(run, run.out)
  }

  function explainStartFailed(run) {
    // Exited already: the output is still on its way, not a failed start.
    if (run.done || run.gotExit) return
    endExplainRun(run, JSON.stringify({ ok: false, error: "could not start herdr-sessions" }))
  }

  function endExplainRun(run, text) {
    run.done = true
    applyExplain(text, run.gen, run.key)
    if (explainRun === run) explainRun = null
    run.destroy()
  }

  function applyExplain(text, gen, key) {
    if (gen !== explainGen || key === "" || key !== explainKey) return
    var data = null
    try { data = JSON.parse(text) } catch (e) { data = null }
    var lines
    if (explainPeek) lines = applyPeek(data)
    else if (!data || typeof data !== "object") lines = ["unexpected output from herdr-sessions"]
    else if (data.ok === true) {
      lines = [String(data.state || "") + (data.rule ? " \u00B7 " + data.rule : "")]
      if (data.evidence) lines.push(String(data.evidence))
      if (data.note) lines.push(String(data.note))
    } else lines = [String(data.error || "herdr could not explain that agent")]
    explainText = lines.join("\n")
    explainPending = false
    var row = rowAt(cursor)
    if (row) showRow(row.sessionIndex, row.agentIndex)
  }

  function peekTime() { return new Date().toTimeString().slice(0, 5) }

  function applyPeek(data) {
    if (data && data.ok === true && typeof data.output === "string") {
      peekNote = "last 40 lines \u00B7 " + peekTime() + " \u00B7 v reads again"
      return [data.output || "nothing on its screen"]
    }
    peekNote = "not read \u00B7 v tries again"
    return [String((data && data.error) || "unexpected output from herdr-sessions")]
  }

  function hideExplain() {
    stopExplainRun()
    explainKey = ""
    explainText = ""
    explainPending = false
    explainPeek = false
    peekNote = ""
  }

  // What this run still says no longer counts.
  function stopExplainRun() {
    explainGen++
    var run = explainRun
    explainRun = null
    if (run) { run.done = true; run.running = false; run.destroy() }
  }

  // The selection can change under a fixed cursor index when a refresh swaps
  // the agent there, so this runs after every rebuild as well.
  function syncExplain() {
    if (explainKey === "") return
    var session = sessionAt(cursor), agent = agentAt(cursor)
    if (!session || !agent || agentKey(session, agent.pane) !== explainKey)
      hideExplain()
  }

  Component {
    id: explainRunner
    Process {
      id: run
      property int gen: 0
      property string key: ""
      property string out: ""
      property int code: 0
      property bool gotOut: false
      property bool gotExit: false
      property bool done: false
      stdout: StdioCollector {
        onStreamFinished: root.explainStore(run, "out", text)
      }
      onExited: function (exitCode) { root.explainStore(run, "exit", exitCode) }
      onRunningChanged: if (!running) root.explainStartFailed(run)
    }
  }

  onCursorChanged: syncExplain()

  function askKillAgent(session) {
    var agent = agentAt(cursor)
    if (!agent || sessionAt(cursor) !== session || !validHcAddress(agent.pane)) return
    if (appRowNotLive(session)) return
    confirmAgent = agent
    ask(session, "appkill")
  }

  function appKill(session, agent) {
    if (appRowNotLive(session)) return
    // CASCADE_KEY_CAP in the script, which could not even start with a longer one.
    if (String(agent.cascadeKey || "").length > 65536) { actionError = "too many agents to end at once"; return }
    appLaunch(["app-kill", agent.pane, String(agent.cascadeKey || "")], "kill", false,
              sessionKey(session), true, { session: session, agent: agent })
  }

  // Always three arguments, so an empty directory or machine stays in place.
  function newAppSpace(host, name, dir) {
    if (!validName(name)) {
      actionError = "not a valid session name"
      return false
    }
    if (!hcAvailable || appStale || (host && appMachineState(host) !== "connected")) {
      actionError = (host || "desktop app") + " is not live"
      return false
    }
    return appLaunch(["app-new", name, dir || "", host || ""], "new", false, "", false)
  }












  onOpenedChanged: {
    HerdrStore.setOpened(ownerToken, opened)
    if (opened) {
      actionError = pendingNotice
      pendingNotice = ""
      if (remote) claimActions()
      // The list may still be the one from the last poll, so place the cursor
      // on what we know now and again when the fresh answer lands.
      cursor = bestRow()
      cursorPlaced = false
    } else {
      closeConfirm()
      hideExplain()
      setFilter("")
      cursor = -1
      cursorPlaced = false
    }
  }










  Component.onCompleted: {
    ownerToken = HerdrActions.register(remote)
    HerdrStore.attach(ownerToken, remote, opened)
    // The store may already hold rows from another surface: draw them now.
    rebuild()
  }
  Component.onDestruction: {
    hideExplain()
    HerdrStore.detach(ownerToken)
    HerdrActions.unregister(ownerToken)
  }

  Connections {
    target: HerdrStore
    function onChanged() { root.rebuild() }
    function onListCompleted() { if (root.textMissing) root.textFileChanged() }
  }

  Connections {
    target: HerdrActions
    function onFinished(owner, kind, meta, result) {
      if (owner === root.ownerToken) root.onResult(kind, meta, result)
    }
    function onUnclaimedChanged() {
      if (root.remote && root.opened) root.claimActions()
    }
  }


}
