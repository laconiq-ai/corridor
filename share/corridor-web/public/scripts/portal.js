/* LaconIQ Corridor v1.3 - Calm v5 Portal & Unified Permissions Dashboard Controller */
(function () {
  'use strict';

  const INSTALL_CMDS = {
    up: 'corridor up',
    full: 'brew install laconiq-ai/tap/corridor && corridor up',
    brew: 'brew tap laconiq-ai/tap && brew install corridor && corridor up'
  };
  const TOUR_STEPS = [
    { badge: 'Step 1 of 4 · One-Command Start', title: 'Run corridor up in Terminal', when: 'Right after installing the Mac app or CLI, whenever you want your installed AI tools connected with zero manual file editing.', what: 'Corridor creates or verifies ~/Projects/my-app, backs up detected AI app configs, seals a 24-hour workspace rule, and launches your local Permissions Dashboard.', snippet: 'corridor up', pane: 'apps' },
    { badge: 'Step 2 of 4 · Scoped Folder Switches', title: 'Flip Plain-English Folder Switches', when: 'When you want an AI assistant to read, edit, or run tests inside one specific project folder for 1 hour, 24 hours, or 7 days.', what: 'Your Mac seals the rule with HMAC-SHA256 in Drawer A. AI tools can never turn switches on or extend timers themselves.', snippet: 'corridor permissions grant --scope workspace_root --target ~/Projects/my-app --ttl 86400', pane: 'permissions' },
    { badge: 'Step 3 of 4 · Human-in-Command Queue', title: 'Approve or Deny in "Needs You"', when: 'Whenever an AI asks to click a UI button, run an unapproved command, or touch a file outside an active write rule.', what: 'Corridor pauses the action and shows you what the AI wants in plain English with Allow Once, Allow 24h, Allow 7d, or Deny.', snippet: 'corridor list-tickets', pane: 'needs-you' },
    { badge: 'Step 4 of 4 · Audit Trail', title: 'Review What Happened', when: 'Any time you want to see what an AI app asked for and what you decided.', what: 'Corridor records each permission check, approval, denial, and workspace action in a hash-chained log on your Mac. The Sealed Audit Trail shows it in order and flags any row that fails the chain check.', snippet: 'corridor audit-verify', pane: 'audit' }
  ];
  // Exact 31 canonical MCP tools + 3 opt-in v1.3 Setup Memory tools = 34 tools
  const ALL_TOOLS = [
    { name: 'desktop_status', group: 'Screen & Apps', desc: 'Check live Corridor Accessibility service health and version.', badge: 'Read-only' },
    { name: 'desktop_permissions', group: 'Screen & Apps', desc: 'Inspect macOS Accessibility trust and interaction mode.', badge: 'Read-only' },
    { name: 'desktop_list_apps', group: 'Screen & Apps', desc: 'List running Mac applications with live RunLoop and window discovery.', badge: 'Read-only' },
    { name: 'desktop_list_windows', group: 'Screen & Apps', desc: 'List visible application windows with bounds and owner PIDs.', badge: 'Read-only' },
    { name: 'desktop_snapshot', group: 'Screen & Apps', desc: 'Capture structured Accessibility UI tree (secure fields masked).', badge: 'Read-only' },
    { name: 'desktop_find_elements', group: 'Screen & Apps', desc: 'Find UI buttons, inputs, or labels matching role or title.', badge: 'Read-only' },
    { name: 'desktop_diff_snapshots', group: 'Screen & Apps', desc: 'Compare current UI tree against a prior snapshot.', badge: 'Read-only' },
    { name: 'desktop_verify_state', group: 'Screen & Apps', desc: 'Verify expected element value or state without mutating UI.', badge: 'Read-only' },
    { name: 'desktop_click', group: 'Screen & Apps', desc: 'Click a UI element reference after human ticket approval.', badge: 'Needs Approval' },
    { name: 'desktop_type', group: 'Screen & Apps', desc: 'Type text into an approved UI field.', badge: 'Needs Approval' },
    { name: 'desktop_set_value', group: 'Screen & Apps', desc: 'Set text value directly on an approved UI control.', badge: 'Needs Approval' },
    { name: 'desktop_press', group: 'Screen & Apps', desc: 'Send a safe keyboard shortcut (destructive combos blocked).', badge: 'Needs Approval' },
    { name: 'desktop_focus', group: 'Screen & Apps', desc: 'Focus a target app or window when allowed by mode.', badge: 'Needs Approval' },
    { name: 'desktop_get_ticket', group: 'Screen & Apps', desc: 'Inspect approval status of a pending or decided ticket.', badge: 'Read-only' },
    { name: 'desktop_reject_ticket', group: 'Screen & Apps', desc: 'Cancel or reject an unapproved action ticket.', badge: 'Safe Cancel' },
    { name: 'desktop_session_status', group: 'Screen & Apps', desc: 'Inspect session lock, operator state, and handover status.', badge: 'Read-only' },
    { name: 'desktop_human_takeover', group: 'Screen & Apps', desc: 'Yield control immediately to the human Mac operator.', badge: 'Human Safety' },
    { name: 'fs_read', group: 'Workspace Files', desc: 'Read UTF-8 or Base64 slices from a file inside an allowed folder.', badge: 'Scoped Read' },
    { name: 'fs_stat', group: 'Workspace Files', desc: 'Check size, permissions, and SHA-256 hash of a workspace path.', badge: 'Scoped Read' },
    { name: 'fs_list', group: 'Workspace Files', desc: 'List files and folders inside your allowed project root.', badge: 'Scoped Read' },
    { name: 'fs_search', group: 'Workspace Files', desc: 'Search code or text inside your allowed workspace folder.', badge: 'Scoped Read' },
    { name: 'fs_write', group: 'Workspace Files', desc: 'Atomically write a non-secret file inside your allowed folder.', badge: 'Ticket / Rule' },
    { name: 'fs_edit', group: 'Workspace Files', desc: 'Replace exact text verified by expected SHA-256 digest.', badge: 'Ticket / Rule' },
    { name: 'proc_start', group: 'Terminal & Clipboard', desc: 'Run a policy-checked command with scrubbed environment inside workspace.', badge: 'Ticket / Rule' },
    { name: 'proc_stdin', group: 'Terminal & Clipboard', desc: 'Send standard input to a managed workspace process.', badge: 'Ticket / Rule' },
    { name: 'proc_status', group: 'Terminal & Clipboard', desc: 'Read output chunks and exit code from a managed process.', badge: 'Scoped Read' },
    { name: 'proc_list', group: 'Terminal & Clipboard', desc: 'List active and finished processes in the current session.', badge: 'Scoped Read' },
    { name: 'proc_kill', group: 'Terminal & Clipboard', desc: 'Terminate a managed process group cleanly.', badge: 'Scoped' },
    { name: 'desktop_screenshot', group: 'Screen & Apps', desc: 'Capture an isolated window PNG (sensitive windows blocked).', badge: 'Window Scoped' },
    { name: 'desktop_clipboard_read', group: 'Terminal & Clipboard', desc: 'Read plain text from clipboard (concealed password data blocked).', badge: 'Ticket / Rule' },
    { name: 'desktop_clipboard_write', group: 'Terminal & Clipboard', desc: 'Write plain text to clipboard after approval or clipboard rule.', badge: 'Ticket / Rule' },
    { name: 'corridor_memory_list', group: 'Setup Memory', desc: 'List harmless workspace sticky notes (e.g. test command, Python path).', badge: 'v1.3 Memory · KEY-1' },
    { name: 'corridor_memory_upsert', group: 'Setup Memory', desc: 'Save a non-authoritative workspace note (blocks keys/tokens/secrets).', badge: 'v1.3 Memory · KEY-1' },
    { name: 'corridor_memory_delete', group: 'Setup Memory', desc: 'Remove a workspace setup sticky note by key.', badge: 'v1.3 Memory · KEY-1' }
  ];
  const BANNED_KEY_PARTS = ['secret', 'token', 'pass', 'key', 'dsn', 'database_url', 'credential', 'private', 'cookie', 'bearer', 'mnemonic'];
  const BANNED_VAL_PREFIXES = [
    ['s', 'k-'].join(''), ['s', 'k_live_'].join(''), ['p', 'k_live_'].join(''), ['r', 'k_live_'].join(''),
    ['lc', 'q_'].join(''), ['lac_', 'live_'].join(''), ['lac_', 'tok_'].join(''),
    ['gh', 'p_'].join(''), ['gh', 'o_'].join(''), ['gh', 'u_'].join(''), ['gh', 's_'].join(''),
    ['github_', 'pat_'].join(''), ['xox', 'b-'].join(''), ['xox', 'p-'].join(''), ['xox', 'a-'].join(''),
    ['ai', 'za'].join(''), ['ak', 'ia'].join(''), ['as', 'ia'].join('')
  ];
  const DB_CRED_SCHEMES = new Set(['postgres', 'postgresql', 'mongodb', 'mongodb+srv', 'redis', 'rediss', 'mysql', 'amqp', 'amqps']);
  const INTERP_EXACT = new Set([
    '*', 'sh', 'bash', 'zsh', 'dash', 'ksh', 'csh', 'tcsh', 'fish', 'env', 'nohup', 'xargs',
    'caffeinate', 'arch', 'xcrun', 'swift', 'php', 'lua', 'perl', 'ruby', 'osascript', 'pwsh', 'powershell', 'cmd'
  ]);
  const INTERP_PFX = ['python', 'pypy', 'node', 'deno', 'bun', 'ruby', 'perl', 'java', 'dotnet'];
  const POLL_INTERVAL_MS = 2500;
  function escapeHtml(val) {
    return String(val == null ? '' : val)
      .replace(/&/g, '&amp;')
      .replace(/</g, '&lt;')
      .replace(/>/g, '&gt;')
      .replace(/"/g, '&quot;')
      .replace(/'/g, '&#39;');
  }
  function isInterpreterTarget(rawTarget) {
    const firstTok = String(rawTarget || '').trim().split(/\s+/)[0] || '';
    const base = (firstTok.split('/').pop() || '').toLowerCase();
    if (!base || INTERP_EXACT.has(base)) return true;
    return INTERP_PFX.some((p) => base.startsWith(p));
  }
  const SAMPLE_EXPIRES = Math.floor(Date.now() / 1000) + 900;
  const state = {
    liveConnected: false, dashboardToken: '', lastLiveFingerprint: '',
    memoryError: null,
    auditIntegrity: { verified: true, eventCount: 3, error: null },
    route: 'overview', dashPane: 'needs-you', selectedTicketId: 'tkt_sample_1',
    toolFilter: 'All', toolSearch: '',
    tickets: [
      {
        ticketId: 'tkt_sample_1', action: 'fs_write', status: 'pending',
        targetDigest: 'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
        argumentsDigest: '8f434346648f6b96df89dda901c5176b10a6d83961dd3c1ac88b59b2dc327aa4',
        expiresAt: SAMPLE_EXPIRES,
        what: 'Write updated unit test file inside your project workspace',
        where: '~/Projects/my-app/tests/test_app.py',
        ifNo: 'No files are modified; the AI assistant receives a polite refusal.'
      },
      {
        ticketId: 'tkt_sample_2', action: 'proc_start', status: 'pending',
        targetDigest: '7a4c91f02b8e4d168a0c5e921b3d4f761a2b3c4d5e6f708192a3b4c5d6e7f809',
        argumentsDigest: '2c9e5d118a4f0b7391e04c62d8f1a3b5c7d9e1f2031425364758697a8b9c0d1e',
        expiresAt: SAMPLE_EXPIRES,
        what: 'Run project test suite in scrubbed sandbox environment',
        where: 'pytest -q (inside ~/Projects/my-app)',
        ifNo: 'Command does not start; your terminal stays untouched.'
      }
    ],
    grants: [
      { grantId: 'grt_preview_24h_root', scope: 'workspace_root', target: '~/Projects/my-app', issuedBy: 'corridor_up_default', expiresAt: Math.floor(Date.now() / 1000) + 86400, recordHmacSha256: '9f84c2e1b7a04d62e518c9037a4b6d8f1e2c5a908b7d4e1f3a6c9e2b5d8f0a1c', active: true }
    ],
    memory: [
      { key: 'python_path', value: '/opt/homebrew/bin/python3', workspaceScope: '~/Projects/my-app', authoritative: false },
      { key: 'test_cmd', value: 'pytest -q', workspaceScope: '~/Projects/my-app', authoritative: false }
    ],
    audit: [
      { seq: 0, event: 'corridor.up.initialized', detail: 'Simulated preview · Workspace ~/Projects/my-app bound', hash: 'e3b0c44298fc1c14...92d1', verified: true },
      { seq: 1, event: 'grant.hmac.sealed', detail: 'Simulated preview · Drawer A workspace_root verified (0600)', hash: '7a4c91f02b8e4d16...4f08', verified: true },
      { seq: 2, event: 'memory.key1.active', detail: 'Simulated preview · Drawer B secret filter armed', hash: '2c9e5d118a4f0b73...8b19', verified: true }
    ]
  };
  function byId(id) { return document.getElementById(id); }
  function showToast(msg) {
    const el = byId('portal-toast');
    if (!el) return;
    el.textContent = msg;
    el.hidden = false;
    clearTimeout(showToast._t);
    showToast._t = setTimeout(() => { el.hidden = true; }, 2600);
  }
  async function copyText(txt, label) {
    try {
      if (navigator.clipboard && navigator.clipboard.writeText) await navigator.clipboard.writeText(txt);
      showToast(label || 'Copied to clipboard');
    } catch (_) {
      showToast('Copy ready: ' + txt.slice(0, 40));
    }
  }
  function shannonEntropy(str) {
    const raw = new TextEncoder().encode(str);
    if (!raw.length) return 0;
    const counts = new Map();
    for (const b of raw) counts.set(b, (counts.get(b) || 0) + 1);
    let ent = 0;
    for (const c of counts.values()) {
      const p = c / raw.length;
      ent -= p * Math.log2(p);
    }
    return ent;
  }
  function renderManualSnippet() {
    const client = byId('cfg-client').value || 'claude-desktop';
    const profile = byId('cfg-profile').value || 'commander';
    const rawWs = (byId('cfg-workspace').value || '~/Projects/my-app').trim() || '~/Projects/my-app';
    const args = profile === 'commander' ? ['--profile', 'commander', '--use-grants', '--allow-root', rawWs, 'mcp'] : ['mcp'];
    const targetEl = byId('cfg-target-file');
    const badgeEl = byId('cfg-format-badge');
    const outEl = byId('cfg-output');
    if (client === 'codex') {
      targetEl.textContent = 'Client target: OpenAI Codex (or run "corridor up" automatically)';
      badgeEl.textContent = 'TOML';
      const qArgs = args.map((a) => `"${a.replace(/\\/g, '\\\\').replace(/"/g, '\\"')}"`).join(', ');
      outEl.textContent = `[mcp_servers."laconiq-corridor"]\ncommand = "corridor"\nargs = [${qArgs}]`;
      return;
    }
    const labels = { 'claude-desktop': 'Claude Desktop', 'claude-code': 'Claude Code CLI', 'cursor': 'Cursor', 'gemini-cli': 'Gemini CLI', 'antigravity': 'Antigravity' };
    targetEl.textContent = `Client target: ${labels[client] || client} (or run "corridor up" automatically)`;
    badgeEl.textContent = 'JSON';
    outEl.textContent = JSON.stringify({ mcpServers: { 'laconiq-corridor': { command: 'corridor', args: args } } }, null, 2);
  }
  function containsCredUrl(lowVal) {
    for (const part of lowVal.split(/\s+/)) {
      if (!part.includes('://')) continue;
      const cleaned = part.replace(/^["',;()[\]{}]+|["',;()[\]{}]+$/g, '');
      const idx = cleaned.indexOf('://');
      if (idx < 0) continue;
      const rawScheme = cleaned.slice(0, idx);
      const scheme = rawScheme.includes('=') ? rawScheme.split('=').pop() : rawScheme;
      const authority = cleaned.slice(idx + 3).split('/')[0];
      const atIdx = authority.indexOf('@');
      if (atIdx < 0) continue;
      const userInfo = authority.slice(0, atIdx);
      if (userInfo.includes(':') || DB_CRED_SCHEMES.has(scheme)) return true;
    }
    return false;
  }
  function validateKey1Client(key, value) {
    const k = (key || '').trim();
    const v = (value || '').trim();
    if (!k) return 'Enter a short preference name such as python_path or test_cmd.';
    if (!/^[A-Za-z0-9._/-]{1,96}$/.test(k)) return 'Preference name may only use letters, numbers, ., _, -, or /.';
    const lk = k.toLowerCase();
    for (const b of BANNED_KEY_PARTS) {
      if (lk.includes(b)) return `ERR_MEMORY_SECRET_REJECTED: Key "${k}" contains "${b}". Workspace Memory only stores harmless setup notes, never credentials.`;
    }
    if (!v || new TextEncoder().encode(value).byteLength > 2048) return 'Enter a setup value (1..2048 UTF-8 bytes).';
    const lv = v.toLowerCase();
    if (lv.includes('-----begin') || lv.includes('private key-----') || lv.startsWith('bearer ') || lv.startsWith('basic ') || lv.includes('authorization: bearer ')) {
      return 'ERR_MEMORY_SECRET_REJECTED: PEM keys and Authorization headers are blocked under KEY-1.';
    }
    if (containsCredUrl(lv)) return 'ERR_MEMORY_SECRET_REJECTED: URLs and database DSNs with embedded credentials are blocked under KEY-1.';
    const tokens = v.split(/[\s="',;()[\]{}]+/).filter(Boolean);
    for (const tok of tokens) {
      const lt = tok.toLowerCase();
      for (const pfx of BANNED_VAL_PREFIXES) {
        if (lt.startsWith(pfx) && lt.length >= pfx.length + 8) return 'ERR_MEMORY_SECRET_REJECTED: API keys and session tokens are blocked under KEY-1.';
      }
      if (tok.startsWith('eyJ') && tok.split('.').length === 3 && tok.length >= 36) return 'ERR_MEMORY_SECRET_REJECTED: JWT tokens are blocked under KEY-1.';
      if (!tok.includes('/') && !tok.includes('\\') && tok.length >= 36 && shannonEntropy(tok) >= 4.25) return 'ERR_MEMORY_SECRET_REJECTED: High-entropy opaque tokens are blocked under KEY-1.';
    }
    return null;
  }
  async function checkLocalDaemon(isBackgroundPoll) {
    const banner = byId('global-mode-banner');
    const textEl = byId('global-mode-text');
    try {
      const resp = await fetch('/api/local/state', { headers: { Accept: 'application/json' }, cache: 'no-store' });
      if (resp.ok) {
        const data = await resp.json();
        if (data && data.ok && data.mode === 'live') {
          const fp = JSON.stringify({ g: data.grants, m: data.memory, me: data.memory_error, t: data.tickets, a: data.audit, ai: data.audit_integrity });
          state.dashboardToken = data.dashboard_token || state.dashboardToken;
          if (isBackgroundPoll && state.liveConnected && fp === state.lastLiveFingerprint) return;
          state.lastLiveFingerprint = fp;
          state.liveConnected = true;
          state.memoryError = data.memory_error || null;
          state.auditIntegrity = data.audit_integrity || { verified: true, eventCount: 0, error: null };
          if (Array.isArray(data.grants)) state.grants = data.grants;
          if (Array.isArray(data.memory)) state.memory = data.memory;
          if (Array.isArray(data.tickets)) {
            state.tickets = data.tickets.map((t) => {
              const loc = t.locator || {};
              const targetWhere = loc.identifier || loc.title || loc.appName || t.refId || 'Local Mac';
              return {
                ticketId: t.ticketId, action: t.action || 'click', status: t.status,
                targetDigest: t.targetDigest || '', argumentsDigest: t.argumentsDigest || '',
                expiresAt: typeof t.expiresAt === 'number' ? t.expiresAt : (Math.floor(Date.now() / 1000) + 300),
                what: `AI requested ${t.action}`, where: targetWhere,
                ifNo: 'Action stays blocked until you approve.'
              };
            });
          }
          if (Array.isArray(data.audit)) {
            state.audit = data.audit.map((a, idx) => ({
              seq: (typeof a.sequenceNumber === 'number') ? a.sequenceNumber : idx,
              event: a.eventType || a.toolName || a.event || a.action || 'audit.event',
              detail: [a.toolName || a.action, a.outcome || a.detail, a.errorCode, a.verificationError].filter(Boolean).join(' · ') || 'Recorded',
              hash: a.eventHash || a.hash || 'MISSING_EVENT_HASH',
              verified: a.verified === true
            }));
          }
          banner.classList.remove('is-sandbox');
          banner.classList.add('is-live');
          textEl.textContent = 'Connected to This Mac (Live Local Daemon · HMAC-SHA256 & CSRF Protected)';
          renderDashboardAll();
          return;
        }
      }
    } catch (_) {}
    if (isBackgroundPoll && !state.liveConnected) return;
    state.liveConnected = false;
    state.lastLiveFingerprint = '';
    banner.classList.remove('is-live');
    banner.classList.add('is-sandbox');
    textEl.textContent = 'Interactive Sandbox Preview - Simulated Data Only (Run "corridor up" in Terminal to control your Mac live)';
    renderDashboardAll();
  }
  async function postLocalAPI(path, method, payload) {
    if (!state.liveConnected) return null;
    const resp = await fetch(path, {
      method: method,
      headers: { 'Content-Type': 'application/json', 'X-Corridor-Dashboard-Token': state.dashboardToken },
      body: JSON.stringify(payload || {})
    });
    const data = await resp.json();
    if (!resp.ok) throw new Error(data.message || 'Local daemon error');
    return data;
  }
  function renderToolsCatalog() {
    const grid = byId('tools-catalog-grid');
    const summary = byId('tool-count-summary');
    const q = state.toolSearch.toLowerCase();
    const filtered = ALL_TOOLS.filter((t) => {
      const groupOk = state.toolFilter === 'All' || t.group === state.toolFilter;
      const searchOk = !q || t.name.toLowerCase().includes(q) || t.desc.toLowerCase().includes(q) || t.group.toLowerCase().includes(q);
      return groupOk && searchOk;
    });
    summary.textContent = `Showing ${filtered.length} of ${ALL_TOOLS.length} tools`;
    grid.innerHTML = filtered.map((t) => `
      <article class="tool-card">
        <div class="tool-card-top">
          <code>${escapeHtml(t.name)}</code>
          <span class="badge-pill ${t.group === 'Setup Memory' ? 'badge-needs' : ''}">${escapeHtml(t.badge)}</span>
        </div>
        <p class="tool-card-desc">${escapeHtml(t.desc)}</p>
      </article>
    `).join('');
  }
  function renderNeedsYou() {
    const pending = state.tickets.filter((t) => t.status === 'pending');
    const countStr = String(pending.length);
    byId('needs-you-top-badge').textContent = countStr;
    byId('rail-needs-badge').textContent = countStr;
    byId('needs-you-status-pill').textContent = pending.length === 0 ? '0 pending (all caught up)' : `${pending.length} pending decision${pending.length === 1 ? '' : 's'}`;
    const listEl = byId('needs-you-list');
    const detailEl = byId('needs-you-detail');
    if (pending.length === 0) {
      listEl.innerHTML = `<div class="panel-card"><p style="margin:0;color:var(--ok);font-weight:600;">✓ All caught up - no AI actions are waiting on you.</p></div>`;
      detailEl.innerHTML = `<h3 class="card-title">Nothing Waiting on You</h3><p class="card-sub" style="margin:0;">Whenever Claude, ChatGPT, Cursor, Codex, or Gemini requests an unapproved click, edit, or command, it pauses here automatically for your decision.</p>`;
      return;
    }
    if (!pending.some((t) => t.ticketId === state.selectedTicketId)) state.selectedTicketId = pending[0].ticketId;
    const sel = pending.find((t) => t.ticketId === state.selectedTicketId) || pending[0];
    listEl.innerHTML = pending.map((t) => `
      <button type="button" class="queue-item ${t.ticketId === state.selectedTicketId ? 'is-selected' : ''}" data-select-ticket="${escapeHtml(t.ticketId)}">
        <div style="display:flex;justify-content:space-between;gap:8px;margin-bottom:4px;">
          <strong>${escapeHtml(t.action)}</strong>
          <span class="badge-pill badge-warn">${state.liveConnected ? 'Live' : 'Simulated'}</span>
        </div>
        <div class="row-sub">${escapeHtml(t.where)}</div>
      </button>
    `).join('');
    const interpOnlyOnce = (sel.action === 'proc_start') && isInterpreterTarget(sel.where);
    const safeSelId = escapeHtml(sel.ticketId);
    const timedButtons = interpOnlyOnce ? '' : `
        <button type="button" class="btn btn-primary btn-sm" data-decide="86400" data-ticket="${safeSelId}">Allow for 24 Hours</button>
        <button type="button" class="btn btn-secondary btn-sm" data-decide="604800" data-ticket="${safeSelId}">Allow for 7 Days</button>`;
    const interpNote = interpOnlyOnce
      ? `<p class="card-sub" style="margin:10px 0 0;">Interpreter commands use Allow Once here so unverified flags cannot widen permissions; add a scoped subcommand prefix in Folders &amp; Permissions if needed.</p>`
      : '';
    detailEl.innerHTML = `
      <span class="badge-pill badge-needs">Human-Only Decision · ${safeSelId}</span>
      <h3 class="card-title" style="margin-top:10px;">${escapeHtml(sel.what)}</h3>
      <div class="tour-explain-grid" style="margin-top:12px;">
        <div class="explain-box">
          <span class="explain-label">Target / Folder</span>
          <p><code>${escapeHtml(sel.where)}</code></p>
        </div>
        <div class="explain-box">
          <span class="explain-label">If You Click Deny</span>
          <p>${escapeHtml(sel.ifNo)}</p>
        </div>
      </div>
      <div class="decision-actions">
        <button type="button" class="btn btn-ok btn-sm" data-decide="once" data-ticket="${safeSelId}">Allow Once</button>${timedButtons}
        <button type="button" class="btn btn-danger btn-sm" data-decide="deny" data-ticket="${safeSelId}">Deny</button>
      </div>${interpNote}
    `;
  }
  function renderGrants() {
    const active = state.grants.filter((g) => g.active !== false);
    byId('rail-grants-badge').textContent = String(active.length);
    const tbody = byId('grants-table-body');
    if (active.length === 0) {
      tbody.innerHTML = `<tr><td colspan="6" style="color:var(--ink-2);">No active folder or tool rules. Every action pauses for explicit approval.</td></tr>`;
      return;
    }
    tbody.innerHTML = active.map((g) => {
      const remHrs = Math.max(0.1, ((g.expiresAt * 1000 - Date.now()) / 3600000)).toFixed(1);
      const macShort = String(g.recordHmacSha256 || '').slice(0, 12) + '...';
      const pfx = (Array.isArray(g.allowedArgPrefix) && g.allowedArgPrefix.length > 0) ? ` (${g.allowedArgPrefix.join(' ')})` : '';
      return `
        <tr>
          <td><strong>${escapeHtml(g.scope)}</strong></td>
          <td><code>${escapeHtml(String(g.target || '') + pfx)}</code></td>
          <td><span class="badge-pill">${escapeHtml(g.issuedBy || 'human')}</span></td>
          <td>in ${escapeHtml(remHrs)}h</td>
          <td><code>${escapeHtml(macShort)}</code></td>
          <td><button type="button" class="btn btn-subtle btn-xs" data-revoke-grant="${escapeHtml(g.grantId)}">Revoke</button></td>
        </tr>
      `;
    }).join('');
  }
  function renderConnectedApps() {
    const grid = byId('connected-apps-grid');
    const apps = [
      ['Claude Desktop', 'Local MCP · Auto-wired when detected by corridor up'],
      ['Claude Code', 'Local CLI MCP · Auto-wired when detected by corridor up'],
      ['Cursor', 'Workspace MCP · Auto-wired when detected by corridor up'],
      ['OpenAI Codex', 'TOML MCP · Auto-wired when detected by corridor up'],
      ['Gemini CLI', 'Local MCP · Auto-wired when detected by corridor up'],
      ['Antigravity', 'Local MCP · Auto-wired when detected by corridor up']
    ];
    grid.innerHTML = apps.map(([name, desc]) => `
      <div class="app-card">
        <div>
          <div style="display:flex;justify-content:space-between;align-items:center;margin-bottom:6px;">
            <strong>${escapeHtml(name)}</strong>
            <span class="badge-pill badge-ok">Supported</span>
          </div>
          <p class="card-sub" style="margin:0;">${escapeHtml(desc)}</p>
        </div>
        <button type="button" class="btn btn-subtle btn-xs" data-copy-text="corridor up">Copy 1-Command Setup</button>
      </div>
    `).join('');
  }
  function renderMemory() {
    byId('rail-memory-badge').textContent = String(state.memory.length);
    const corruptEl = byId('memory-corrupt-banner');
    if (corruptEl) {
      if (state.memoryError) { corruptEl.textContent = state.memoryError; corruptEl.hidden = false; }
      else { corruptEl.hidden = true; corruptEl.textContent = ''; }
    }
    const tbody = byId('memory-table-body');
    if (state.memory.length === 0) {
      tbody.innerHTML = `<tr><td colspan="5" style="color:var(--ink-2);">No workspace sticky notes saved yet.</td></tr>`;
      return;
    }
    tbody.innerHTML = state.memory.map((m) => {
      const sc = m.workspaceScope || 'global';
      return `
        <tr>
          <td><code>${escapeHtml(m.key)}</code></td>
          <td><code>${escapeHtml(m.value)}</code></td>
          <td><code>${escapeHtml(sc)}</code></td>
          <td><span class="badge-pill">Non-Authoritative</span></td>
          <td><button type="button" class="btn btn-subtle btn-xs" data-del-mem="${escapeHtml(m.key)}" data-del-scope="${escapeHtml(sc)}">Delete</button></td>
        </tr>
      `;
    }).join('');
  }
  function renderAudit() {
    const tbody = byId('audit-table-body');
    const tamperBanner = byId('audit-tamper-banner');
    const railBadge = byId('rail-audit-badge');
    const isTampered = Boolean(state.auditIntegrity && state.auditIntegrity.verified === false);
    if (tamperBanner) {
      if (isTampered) {
        tamperBanner.textContent = `AUDIT CHAIN TAMPER DETECTED: ${state.auditIntegrity.error || 'One or more audit.jsonl rows failed 18-field SHA-256 chain verification.'}`;
        tamperBanner.hidden = false;
      } else {
        tamperBanner.hidden = true;
        tamperBanner.textContent = '';
      }
    }
    if (railBadge) {
      railBadge.textContent = isTampered ? 'TAMPERED' : 'SHA-256';
      railBadge.classList.toggle('badge-needs', isTampered);
      railBadge.classList.toggle('badge-ok', !isTampered);
    }
    if (state.audit.length === 0) {
      tbody.innerHTML = `<tr><td colspan="4" style="color:var(--ink-2);">No audit entries recorded in this session yet.</td></tr>`;
      return;
    }
    tbody.innerHTML = state.audit.map((a, idx) => {
      const seqNum = (typeof a.seq === 'number') ? a.seq : idx;
      const rowOk = a.verified === true && !isTampered;
      const rawHash = String(a.hash || 'MISSING_EVENT_HASH');
      const shortHash = rawHash.length > 20 ? `${rawHash.slice(0, 12)}...${rawHash.slice(-6)}` : rawHash;
      const statusPill = rowOk
        ? `<span class="badge-pill badge-ok">Verified</span>`
        : `<span class="badge-pill badge-needs">UNVERIFIED / TAMPERED</span>`;
      return `
        <tr>
          <td>#${escapeHtml(seqNum)}</td>
          <td><code>${escapeHtml(a.event || 'audit.event')}</code></td>
          <td>${escapeHtml(a.detail || 'Recorded')}</td>
          <td><code>${escapeHtml(shortHash)}</code> ${statusPill}</td>
        </tr>
      `;
    }).join('');
  }
  function renderDashboardAll() {
    renderNeedsYou(); renderGrants(); renderConnectedApps(); renderMemory(); renderAudit();
  }
  function setRoute(route, dashPane) {
    state.route = route === 'dashboard' ? 'dashboard' : 'overview';
    byId('view-overview').classList.toggle('is-active', state.route === 'overview');
    byId('view-dashboard').classList.toggle('is-active', state.route === 'dashboard');
    byId('top-view-overview').classList.toggle('is-active', state.route === 'overview');
    byId('top-view-dashboard').classList.toggle('is-active', state.route === 'dashboard');
    if (dashPane) setDashPane(dashPane);
  }
  function setDashPane(pane) {
    state.dashPane = pane;
    document.querySelectorAll('.rail-btn').forEach((b) => b.classList.toggle('is-active', b.getAttribute('data-dash-pane') === pane));
    document.querySelectorAll('.dash-pane').forEach((p) => p.classList.toggle('is-active', p.id === `pane-${pane}`));
  }
  function setTheme(mode) {
    document.documentElement.setAttribute('data-theme-mode', mode);
    try { localStorage.setItem('corridor-theme', mode); } catch (_) {}
    document.querySelectorAll('[data-theme-set]').forEach((b) => {
      const active = b.getAttribute('data-theme-set') === mode;
      b.classList.toggle('is-active', active);
      b.setAttribute('aria-pressed', String(active));
    });
  }
  function wireEvents() {
    const path = window.location.pathname.toLowerCase();
    if (path.includes('/dashboard') || path.includes('/devices') || path.includes('/up') || window.location.hash === '#dashboard') setRoute('dashboard');
    byId('top-view-overview').addEventListener('click', () => setRoute('overview'));
    byId('top-view-dashboard').addEventListener('click', () => setRoute('dashboard'));
    byId('header-open-dashboard').addEventListener('click', () => setRoute('dashboard'));
    byId('hero-open-dashboard').addEventListener('click', () => setRoute('dashboard'));
    byId('brand-home-link').addEventListener('click', (e) => { e.preventDefault(); setRoute('overview'); });
    byId('retry-daemon-btn').addEventListener('click', () => checkLocalDaemon(false));
    document.querySelectorAll('[data-theme-set]').forEach((btn) => btn.addEventListener('click', () => setTheme(btn.getAttribute('data-theme-set'))));
    document.querySelectorAll('[data-install-tab]').forEach((tab) => {
      tab.addEventListener('click', () => {
        const key = tab.getAttribute('data-install-tab');
        document.querySelectorAll('[data-install-tab]').forEach((t) => {
          const on = t === tab;
          t.classList.toggle('is-active', on);
          t.setAttribute('aria-selected', String(on));
        });
        byId('hero-cmd-code').textContent = INSTALL_CMDS[key] || INSTALL_CMDS.up;
      });
    });
    byId('hero-cmd-copy').addEventListener('click', () => copyText(byId('hero-cmd-code').textContent, 'Copied setup command'));
    let activeTourIdx = 0;
    document.querySelectorAll('.tour-step-card').forEach((card) => {
      card.addEventListener('click', () => {
        activeTourIdx = Number(card.getAttribute('data-step') || 0);
        const step = TOUR_STEPS[activeTourIdx] || TOUR_STEPS[0];
        document.querySelectorAll('.tour-step-card').forEach((c, idx) => {
          c.classList.toggle('is-selected', idx === activeTourIdx);
          c.setAttribute('aria-selected', String(idx === activeTourIdx));
        });
        byId('tour-detail-badge').textContent = step.badge;
        byId('tour-detail-title').textContent = step.title;
        byId('tour-when').textContent = step.when;
        byId('tour-what').textContent = step.what;
        byId('tour-snippet').textContent = step.snippet;
      });
    });
    byId('tour-copy-btn').addEventListener('click', () => copyText(byId('tour-snippet').textContent, 'Copied step command'));
    byId('tour-open-view-btn').addEventListener('click', () => setRoute('dashboard', (TOUR_STEPS[activeTourIdx] || TOUR_STEPS[0]).pane));
    ['cfg-client', 'cfg-profile', 'cfg-workspace'].forEach((id) => {
      const el = byId(id);
      el.addEventListener('input', renderManualSnippet);
      el.addEventListener('change', renderManualSnippet);
    });
    byId('cfg-copy-btn').addEventListener('click', () => copyText(byId('cfg-output').textContent, 'Copied client snippet'));
    byId('tool-search-input').addEventListener('input', (e) => { state.toolSearch = e.target.value || ''; renderToolsCatalog(); });
    document.querySelectorAll('[data-tool-filter]').forEach((pill) => {
      pill.addEventListener('click', () => {
        state.toolFilter = pill.getAttribute('data-tool-filter') || 'All';
        document.querySelectorAll('[data-tool-filter]').forEach((p) => p.classList.toggle('is-active', p === pill));
        renderToolsCatalog();
      });
    });
    document.querySelectorAll('[data-dash-pane]').forEach((btn) => btn.addEventListener('click', () => setDashPane(btn.getAttribute('data-dash-pane'))));
    byId('save-folder-grants-btn').addEventListener('click', async () => {
      const folder = (byId('grant-folder-input').value || '~/Projects/my-app').trim();
      const ttl = Number(byId('grant-ttl-select').value || 86400);
      const specs = [];
      if (byId('sw-read').checked) specs.push({ scope: 'workspace_root', target: folder, allowed_arg_prefix: [] });
      if (byId('sw-write').checked) specs.push({ scope: 'scoped_writes', target: folder, allowed_arg_prefix: [] });
      if (byId('sw-cmd').checked) {
        specs.push({ scope: 'command_prefix', target: 'pytest', allowed_arg_prefix: [] });
        specs.push({ scope: 'command_prefix', target: 'swift', allowed_arg_prefix: ['test'] });
      }
      if (byId('sw-clip').checked) specs.push({ scope: 'clipboard', target: '*', allowed_arg_prefix: [] });
      if (specs.length === 0) { showToast('Select at least one permission switch'); return; }
      try {
        for (const item of specs) {
          if (state.liveConnected) {
            await postLocalAPI('/api/local/grants', 'POST', { scope: item.scope, target: item.target, ttl_seconds: ttl, allowed_arg_prefix: item.allowed_arg_prefix });
          } else {
            state.grants.push({
              grantId: 'grt_sim_' + Math.random().toString(36).slice(2, 9), scope: item.scope, target: item.target,
              allowedArgPrefix: item.allowed_arg_prefix, issuedBy: 'sandbox_preview',
              expiresAt: Math.floor(Date.now() / 1000) + ttl, recordHmacSha256: 'simulated_hmac_sha256_seal_preview', active: true
            });
          }
        }
        if (state.liveConnected) await checkLocalDaemon(false); else renderDashboardAll();
        showToast('Saved time-boxed permission rule');
      } catch (err) { showToast(err.message); }
    });
    byId('emergency-revoke-all-btn').addEventListener('click', async () => {
      try {
        if (state.liveConnected) { await postLocalAPI('/api/local/revoke-all', 'POST', {}); await checkLocalDaemon(false); }
        else { state.grants = []; renderDashboardAll(); }
        showToast('Emergency Revoke All complete - all active grants revoked');
      } catch (err) { showToast(err.message); }
    });
    byId('mem-save-btn').addEventListener('click', async () => {
      const key = byId('mem-key-input').value || '';
      const val = byId('mem-val-input').value || '';
      const scope = byId('mem-scope-input').value || '~/Projects/my-app';
      const alertEl = byId('mem-key1-alert');
      const errMsg = validateKey1Client(key, val);
      if (errMsg) { alertEl.textContent = errMsg; alertEl.hidden = false; return; }
      alertEl.hidden = true;
      try {
        if (state.liveConnected) {
          await postLocalAPI('/api/local/memory', 'POST', { key: key.trim(), value: val.trim(), workspace: scope.trim() });
          await checkLocalDaemon(false);
        } else {
          state.memory = state.memory.filter((m) => m.key !== key.trim());
          state.memory.push({ key: key.trim(), value: val.trim(), workspaceScope: scope.trim(), authoritative: false });
          renderMemory();
        }
        byId('mem-key-input').value = '';
        byId('mem-val-input').value = '';
        showToast('Saved non-authoritative setup sticky note');
      } catch (err) { alertEl.textContent = err.message; alertEl.hidden = false; }
    });
    byId('copy-corridor-up-apps').addEventListener('click', () => copyText('corridor up', 'Copied corridor up'));
    byId('export-audit-btn').addEventListener('click', () => copyText(JSON.stringify({ integrity: state.auditIntegrity, events: state.audit }, null, 2), 'Copied audit log JSON'));
    document.body.addEventListener('click', async (e) => {
      const copyBtn = e.target.closest('[data-copy-text]');
      if (copyBtn) { copyText(copyBtn.getAttribute('data-copy-text'), 'Copied'); return; }
      const selTkt = e.target.closest('[data-select-ticket]');
      if (selTkt) { state.selectedTicketId = selTkt.getAttribute('data-select-ticket'); renderNeedsYou(); return; }
      const decBtn = e.target.closest('[data-decide]');
      if (decBtn) {
        const dec = decBtn.getAttribute('data-decide');
        const tid = decBtn.getAttribute('data-ticket');
        try {
          if (state.liveConnected) {
            const isDeny = dec === 'deny';
            const ttl = (!isDeny && dec !== 'once') ? Number(dec) : null;
            await postLocalAPI('/api/local/tickets/decide', 'POST', { ticket_id: tid, decision: isDeny ? 'deny' : 'approve', ttl_seconds: ttl });
            await checkLocalDaemon(false);
          } else {
            const found = state.tickets.find((t) => t.ticketId === tid);
            if (found) found.status = dec === 'deny' ? 'rejected' : 'approved';
            if (dec !== 'deny' && dec !== 'once' && !(found && found.action === 'proc_start' && isInterpreterTarget(found.where))) {
              state.grants.push({
                grantId: 'grt_sim_' + Math.random().toString(36).slice(2, 8), scope: 'scoped_writes', target: '~/Projects/my-app',
                allowedArgPrefix: [], issuedBy: 'needs_you_human', expiresAt: Math.floor(Date.now() / 1000) + Number(dec),
                recordHmacSha256: 'simulated_hmac_sha256_seal', active: true
              });
            }
            renderDashboardAll();
          }
          showToast(dec === 'deny' ? 'Denied request' : 'Approved request');
        } catch (err) { showToast(err.message); }
        return;
      }
      const revBtn = e.target.closest('[data-revoke-grant]');
      if (revBtn) {
        const gid = revBtn.getAttribute('data-revoke-grant');
        if (state.liveConnected) { await postLocalAPI('/api/local/grants', 'POST', { action: 'revoke', grant_id: gid }); await checkLocalDaemon(false); }
        else { state.grants = state.grants.filter((g) => g.grantId !== gid); renderGrants(); }
        showToast('Revoked permission grant');
        return;
      }
      const delMem = e.target.closest('[data-del-mem]');
      if (delMem) {
        const k = delMem.getAttribute('data-del-mem'), sc = delMem.getAttribute('data-del-scope') || 'global';
        if (state.liveConnected) { await postLocalAPI('/api/local/memory', 'DELETE', { key: k, workspace: sc }); await checkLocalDaemon(false); }
        else { state.memory = state.memory.filter((m) => m.key !== k); renderMemory(); }
        showToast('Deleted setup sticky note');
      }
    });
    const backdrop = byId('cmd-modal-backdrop');
    const cmdInput = byId('cmd-modal-input');
    const cmdResults = byId('cmd-modal-results');
    const paletteItems = [
      ['Copy 1-Command Setup (corridor up)', () => copyText('corridor up', 'Copied corridor up')],
      ['Go to Needs You Approval Queue', () => setRoute('dashboard', 'needs-you')],
      ['Go to Folders & Time-Boxed Permissions', () => setRoute('dashboard', 'permissions')],
      ['Go to Connected AI Apps', () => setRoute('dashboard', 'apps')],
      ['Go to Workspace Setup Memory', () => setRoute('dashboard', 'memory')],
      ['Go to Sealed Audit Trail', () => setRoute('dashboard', 'audit')],
      ['Switch Theme: Light / Dark / Auto', () => {
        const cur = document.documentElement.getAttribute('data-theme-mode') || 'auto';
        setTheme(cur === 'auto' ? 'dark' : cur === 'dark' ? 'light' : 'auto');
      }]
    ];
    function renderPalette(q) {
      const low = (q || '').toLowerCase();
      const matches = paletteItems.filter(([label]) => !low || label.toLowerCase().includes(low));
      cmdResults.innerHTML = matches.map(([label], i) => `<button type="button" class="cmd-item" data-cmd-idx="${i}"><span>${escapeHtml(label)}</span><span>Enter</span></button>`).join('');
      cmdResults.querySelectorAll('[data-cmd-idx]').forEach((b) => {
        b.addEventListener('click', () => {
          const item = matches[Number(b.getAttribute('data-cmd-idx'))];
          backdrop.hidden = true;
          if (item) item[1]();
        });
      });
    }
    byId('cmd-k-trigger').addEventListener('click', () => { backdrop.hidden = false; cmdInput.value = ''; renderPalette(''); cmdInput.focus(); });
    cmdInput.addEventListener('input', () => renderPalette(cmdInput.value));
    backdrop.addEventListener('click', (e) => { if (e.target === backdrop) backdrop.hidden = true; });
    document.addEventListener('keydown', (e) => {
      if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === 'k') {
        e.preventDefault();
        backdrop.hidden = !backdrop.hidden;
        if (!backdrop.hidden) { cmdInput.value = ''; renderPalette(''); cmdInput.focus(); }
      } else if (e.key === 'Escape' && !backdrop.hidden) {
        backdrop.hidden = true;
      }
    });
    setInterval(() => {
      if (state.liveConnected && document.visibilityState !== 'hidden') checkLocalDaemon(true);
    }, POLL_INTERVAL_MS);
    document.addEventListener('visibilitychange', () => {
      if (state.liveConnected && document.visibilityState === 'visible') checkLocalDaemon(true);
    });
  }
  try {
    const savedTheme = localStorage.getItem('corridor-theme');
    if (savedTheme) setTheme(savedTheme);
  } catch (_) {}
  renderManualSnippet();
  renderToolsCatalog();
  renderDashboardAll();
  wireEvents();
  checkLocalDaemon(false);
})();
