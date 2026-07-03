// AI Statusline —— VS Code 渲染端
// 定时调用 `ai-statusline --source claude-code-live --format json`,把标准化 JSON
// 渲染到底部状态栏;悬停显示明细表,点击立即刷新。零依赖纯 JS,无需构建。
const vscode = require('vscode');
const cp = require('child_process');
const os = require('os');

let item = null;
let timer = null;
let inflight = false;
let inflightAt = 0;     // watchdog:回调若因异常永不触发,60s 后自动解锁
let lastGood = null;    // 最近一次成功的标准化 JSON
let lastGoodAt = null;  // Date
let lastError = null;

function cfg() {
  return vscode.workspace.getConfiguration('aiStatusline');
}

function expandHome(p) {
  return p && p.startsWith('~') ? os.homedir() + p.slice(1) : p;
}

function money(x) {
  return '$' + Number(x).toFixed(2);
}

function comma(n) {
  return Number(n).toLocaleString('en-US');
}

// quota 段:time 模式(时间估算)或缓存已过鲜(stale_seconds)前缀 ≈ 以区别实时精确额度
function quotaPct(q, which) {
  const v = q[which + '_remaining_percent'];
  if (v == null) return null;
  const approx = q[which + '_mode'] === 'time' || q.stale_seconds != null;
  return (approx ? '≈' : '') + v + '%';
}

// 标准化 JSON 全空(空 quota/usage 且无 model)= source/binPath 配错,不能当成功渲染
function hasData(d) {
  if (!d || typeof d !== 'object') return false;
  const q = d.quota || {};
  const u = d.usage || {};
  return !!d.model ||
    q.short_remaining_percent != null || q.long_remaining_percent != null ||
    Object.values(u).some((v) => v != null);
}

function buildText(d) {
  const q = d.quota || {};
  const u = d.usage || {};
  const seg = [];
  const s = quotaPct(q, 'short');
  if (s) seg.push('⚡' + s);
  const l = quotaPct(q, 'long');
  if (l) seg.push('📅' + l);
  if (d.model) seg.push('🤖' + d.model);
  if (u.today_cost != null) seg.push('💰' + money(u.today_cost));
  if (u.burn_rate_hour != null) seg.push('🔥' + money(u.burn_rate_hour) + '/h');
  if (u.context_percent != null) seg.push('🧠' + u.context_percent + '%');
  return seg.length ? seg.join('  ') : '⚡ --';
}

function buildTooltip(d) {
  const q = d.quota || {};
  const u = d.usage || {};
  const rows = [];
  const est = (mode) => {
    if (mode === 'time') return ' _(时间估算)_';
    if (q.stale_seconds != null) return ' _(缓存于 ' + Math.round(q.stale_seconds / 60) + ' 分钟前)_';
    return '';
  };

  if (q.short_remaining_percent != null) {
    rows.push(['⚡ 5h 额度剩余', quotaPct(q, 'short') +
      (q.short_reset ? ' · 重置 ' + q.short_reset : '') + est(q.short_mode)]);
  }
  if (q.long_remaining_percent != null) {
    rows.push(['📅 周额度剩余', quotaPct(q, 'long') +
      (q.long_reset ? ' · 重置 ' + q.long_reset : '') + est(q.long_mode)]);
  }
  if (d.model) rows.push(['🤖 模型', d.model]);
  if (u.session_cost != null) rows.push(['💰 本次会话', money(u.session_cost)]);
  if (u.today_cost != null) rows.push(['💰 今日', money(u.today_cost)]);
  if (u.block_cost != null) rows.push(['💰 当前段', money(u.block_cost)]);
  if (u.burn_rate_hour != null) rows.push(['🔥 燃烧速率', money(u.burn_rate_hour) + '/小时']);
  if (u.context_tokens != null) {
    rows.push(['🧠 上下文', comma(u.context_tokens) + ' tokens' +
      (u.context_percent != null ? ' (' + u.context_percent + '%)' : '')]);
  }

  const lines = ['**AI Statusline** · ' + (d.source || ''), ''];
  if (rows.length) {
    lines.push('| | |');
    lines.push('|---|---|');
    for (const [k, v] of rows) lines.push('| ' + k + ' | ' + v + ' |');
  } else {
    lines.push('暂无数据');
  }
  lines.push('');
  const foot = [];
  if (lastGoodAt) foot.push('更新于 ' + lastGoodAt.toLocaleTimeString('zh-CN', { hour12: false }));
  if (lastError) foot.push('⚠ 最近一次刷新失败: ' + lastError);
  foot.push('点击立即刷新');
  lines.push(foot.join(' · '));

  const md = new vscode.MarkdownString(lines.join('\n'));
  md.isTrusted = false;
  return md;
}

function render() {
  if (!item) return;
  if (lastGood) {
    item.text = buildText(lastGood) + (lastError ? ' ⚠' : '');
    item.tooltip = buildTooltip(lastGood);
    item.backgroundColor = lastError
      ? new vscode.ThemeColor('statusBarItem.warningBackground')
      : undefined;
  } else {
    item.text = '⚡ --' + (lastError ? ' ⚠' : '');
    item.tooltip = lastError
      ? new vscode.MarkdownString('ai-statusline 执行失败:\n\n```\n' + lastError + '\n```')
      : '等待首次采集…';
    item.backgroundColor = lastError
      ? new vscode.ThemeColor('statusBarItem.warningBackground')
      : undefined;
  }
}

// Dock 启动的 VS Code 扩展宿主 PATH 往往没有 Homebrew 目录,jq/ccusage 会静默失踪
function execEnv() {
  const extra = ['/opt/homebrew/bin', '/usr/local/bin', '/usr/bin', '/bin'];
  const cur = (process.env.PATH || '').split(':').filter(Boolean);
  for (const d of extra) if (!cur.includes(d)) cur.push(d);
  return Object.assign({}, process.env, { PATH: cur.join(':') });
}

const EXEC_TIMEOUT_MS = 25000;

function refresh() {
  if (!item) return;
  if (inflight && Date.now() - inflightAt < 60000) return;
  inflight = true;
  inflightAt = Date.now();
  const bin = expandHome(cfg().get('binPath') || '~/.claude/skills/ai-statusline/bin/ai-statusline');
  const source = cfg().get('source') || 'claude-code-live';
  let child = null;
  let killTimer = null;
  const finish = (err, stdout, stderr) => {
    inflight = false;
    if (killTimer) clearTimeout(killTimer);
    if (!err && stdout) {
      try {
        const parsed = JSON.parse(stdout);
        if (hasData(parsed)) {
          lastGood = parsed;
          lastGoodAt = new Date();
          lastError = null;
          render();
          return;
        }
        lastError = '输出为空(检查 aiStatusline.source / binPath 配置)';
      } catch (e) {
        lastError = '输出解析失败: ' + e.message;
      }
    } else {
      lastError = err
        ? ((err.killed || err.signal === 'SIGKILL') ? '执行超时' : String(err.message || err).split('\n')[0])
        : '无输出';
      if (stderr) lastError += ' · ' + String(stderr).slice(0, 200);
    }
    render();
  };
  try {
    // detached: bash 自成进程组,超时整组 SIGKILL(execFile 自带 timeout 只杀 bash,不杀 jq/ccusage 孙进程)
    child = cp.execFile(
      '/bin/bash',
      [bin, '--source', source, '--format', 'json'],
      { maxBuffer: 1024 * 1024, detached: true, env: execEnv() },
      finish
    );
  } catch (e) {
    inflight = false;
    lastError = '启动失败: ' + e.message;
    render();
    return;
  }
  killTimer = setTimeout(() => {
    try { if (child.pid) process.kill(-child.pid, 'SIGKILL'); } catch (_) { /* 已退出 */ }
  }, EXEC_TIMEOUT_MS);
  try { if (child.stdin) child.stdin.end(); } catch (_) { /* stdin 已关闭则忽略 */ }
}

function schedule() {
  if (timer) clearInterval(timer);
  const secs = Math.max(10, Number(cfg().get('intervalSeconds')) || 20);
  timer = setInterval(refresh, secs * 1000);
}

function activate(context) {
  item = vscode.window.createStatusBarItem('aiStatusline', vscode.StatusBarAlignment.Right, 0);
  item.name = 'AI Statusline';
  item.text = '⚡ …';
  item.command = 'aiStatusline.refresh';
  item.show();
  context.subscriptions.push(item);

  context.subscriptions.push(
    vscode.commands.registerCommand('aiStatusline.refresh', refresh)
  );
  context.subscriptions.push(
    vscode.workspace.onDidChangeConfiguration((e) => {
      if (e.affectsConfiguration('aiStatusline')) {
        schedule();
        refresh();
      }
    })
  );

  schedule();
  refresh();
}

function deactivate() {
  if (timer) clearInterval(timer);
  timer = null;
}

module.exports = { activate, deactivate };
