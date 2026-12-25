import { React, run } from "uebersicht";

const h = React.createElement;
const widget = "./notchtempo.widget/lib";
const powerScaleWatts = 50;
const readMusic = "/usr/bin/osascript -l JavaScript " + widget + "/music.jxa";
const commands = {
  previous: readMusic + " previous",
  toggle: readMusic + " toggle",
  next: readMusic + " next",
  open: "/usr/bin/open -a /System/Applications/Music.app"
};

export const refreshFrequency = 3000;

export const className = `
  top: 44px;
  right: 28px;
  pointer-events: auto;
`;

export const initialState = {
  metrics: {},
  history: [],
  music: { status: "loading" },
  busy: false,
  showCores: false,
  metricsError: false
};

let musicPoll = null;
let actionPending = false;

export const command = (dispatch) => {
  run(widget + "/metrics")
    .then(output => dispatch({ type: "sample", data: JSON.parse(output) }))
    .catch(() => dispatch({ type: "sampleError" }));
  pollMusic(dispatch);
};

function pollMusic(dispatch) {
  if (!musicPoll && !actionPending) {
    musicPoll = run(readMusic + " status")
      .then(output => JSON.parse(output))
      .catch(() => ({ status: "unavailable" }))
      .then(data => {
        musicPoll = null;
        if (!actionPending) dispatch({ type: "music", data });
      });
  }
}

const control = async (action, dispatch) => {
  if (action === "open") {
    // Launching Music doesn't need a player response or automation access.
    try { await run(commands.open); }
    catch { dispatch({ type: "music", data: { status: "unavailable" } }); }
    return;
  }
  if (actionPending) return;
  actionPending = true;
  dispatch({ type: "busy" });
  try {
    await musicPoll;
    const output = await run(commands[action]);
    dispatch({ type: "music", data: JSON.parse(output) });
  } catch (error) {
    dispatch({ type: "music", data: { status: "unavailable" } });
  } finally {
    actionPending = false;
  }
};

export const updateState = (event, state) => {
  switch (event.type) {
    case "sample": {
      const cpu = event.data.cpu;
      const history = state.history.concat(Number.isFinite(cpu) ? cpu : null).slice(-28);
      return { ...state, metrics: event.data, metricsError: false, history };
    }
    case "sampleError":
      return { ...state, metrics: {}, metricsError: true, history: state.history.concat(null).slice(-28) };
    case "busy":
      return { ...state, busy: true };
    case "toggleCores":
      return { ...state, showCores: !state.showCores };
    case "music":
      return { ...state, music: event.data, busy: false };
    case "output":
      return { ...state, output: event.data };
    default:
      return state;
  }
};

const css = `
  @property --dp-cpu-primary {
    syntax: "<angle>";
    inherits: true;
    initial-value: 0deg;
  }
  @property --dp-cpu-total {
    syntax: "<angle>";
    inherits: true;
    initial-value: 0deg;
  }
  .notchtempo {
    box-sizing: border-box;
    width: min(360px, calc(100vw - 56px));
    min-width: 255px;
    padding: 18px;
    color: #f5f4f1;
    background: radial-gradient(ellipse at 100% 0%, #303641 0%, transparent 57%), #1a1d23;
    border: 1px solid #ffffff24;
    border-radius: 24px;
    box-shadow: 0 12px 34px #090b104d, inset 0 1px #ffffff0a;
    font: 13px/1.4 -apple-system, BlinkMacSystemFont, "PingFang SC", sans-serif;
    text-align: left;
    user-select: none;
    --dp-cpu-primary-color: #a1e9c7;
    --dp-cpu-secondary-color: #75c9f7;
  }
  .notchtempo * { box-sizing: border-box; }
  .notchtempo .dp-grid { display: grid; grid-template-columns: repeat(3, minmax(0, 1fr)); gap: 4px; }
  .notchtempo .dp-metric {
    min-width: 0; display: grid; justify-items: center; align-content: start; text-align: center;
    --dp-accent: #a1e9c7;
  }
  .notchtempo .dp-memory { --dp-accent: #b6c5ff; }
  .notchtempo .dp-power { --dp-accent: #f3bd91; }
  .notchtempo .dp-dial {
    position: relative; display: grid; place-items: center; width: min(92px, 100%); aspect-ratio: 1;
    border-radius: 50%; background: radial-gradient(circle, #151920 53%, transparent 73%);
  }
  .notchtempo .dp-dial::before {
    content: ''; position: absolute; inset: 0; border-radius: inherit;
    background: conic-gradient(var(--dp-accent) var(--dp-fill), #ffffff19 var(--dp-fill));
    -webkit-mask-image: radial-gradient(circle closest-side, transparent calc(100% - 5px), #000 calc(100% - 4px), #000 99%, transparent 100%);
    mask-image: radial-gradient(circle closest-side, transparent calc(100% - 5px), #000 calc(100% - 4px), #000 99%, transparent 100%);
  }
  .notchtempo .dp-cpu .dp-dial {
    transition: --dp-cpu-primary 400ms ease, --dp-cpu-total 400ms ease;
  }
  .notchtempo .dp-cpu .dp-dial::before {
    background: conic-gradient(
      var(--dp-cpu-primary-color) 0deg var(--dp-cpu-primary),
      var(--dp-cpu-secondary-color) var(--dp-cpu-primary) var(--dp-cpu-total),
      #ffffff19 var(--dp-cpu-total) 360deg
    );
  }
  @media (prefers-reduced-motion: reduce) {
    .notchtempo .dp-cpu .dp-dial { transition: none; }
  }
  .notchtempo .dp-label, .notchtempo .dp-detail { color: #b5bdc9; font-size: 10px; white-space: nowrap; }
  .notchtempo .dp-label { color: var(--dp-accent); font-size: 11px; font-weight: 600; }
  .notchtempo .dp-detail { margin-top: 6px; white-space: normal; }
  .notchtempo button.dp-dial-action {
    position: absolute; inset: 0; width: 100%; height: 100%; border-radius: 50%;
  }
  .notchtempo button.dp-dial-action:hover { background-color: #ffffff10; }
  .notchtempo .dp-cpu-details { margin-top: 10px; }
  .notchtempo .dp-cpu-legend {
    display: flex; flex-wrap: wrap; gap: 4px 12px; color: #b5bdc9; font-size: 10px;
    font-variant-numeric: tabular-nums;
  }
  .notchtempo .dp-cpu-legend span::before {
    content: ''; display: inline-block; width: 6px; height: 6px; margin-right: 5px;
    border-radius: 50%; background: var(--dp-core-color);
  }
  .notchtempo .dp-core-list {
    display: grid; grid-template-columns: repeat(auto-fit, minmax(93px, 1fr)); gap: 5px;
    margin: 10px 0 3px; padding: 0; list-style: none;
  }
  .notchtempo .dp-core-list li {
    display: grid; grid-template-columns: minmax(0, 1fr) auto; padding: 5px 6px; gap: 1px 3px;
    border: 1px solid #ffffff13; border-left: 2px solid var(--dp-core-color); border-radius: 5px;
    background: #10141c55; font-size: 10px; font-variant-numeric: tabular-nums;
  }
  .notchtempo .dp-core-list small { grid-column: 1 / -1; color: #b5bdc9; font-size: inherit; }
  .notchtempo .dp-value {
    margin-top: 1px; white-space: nowrap; font-size: 22px; line-height: 1.1; font-weight: 610;
    letter-spacing: -.045em; font-variant-numeric: tabular-nums;
  }
  .notchtempo .dp-unit { margin-left: 3px; color: #bec5cf; font-size: 12px; letter-spacing: 0; }
  .notchtempo .dp-chart { padding: 11px 2px 13px; }
  .notchtempo .dp-chart-label {
    display: flex; justify-content: space-between; gap: 8px; margin-bottom: 5px;
    color: #b5bdc9; font-size: 10px;
  }
  .notchtempo .dp-bars {
    display: grid; grid-template-columns: repeat(28, 1fr); align-items: end; gap: 3px;
    height: 29px; border-bottom: 1px solid #a4b8c62b;
  }
  .notchtempo .dp-bars i { display: block; border-radius: 2px 2px 0 0; background: #8ee9bd8a; }
  .notchtempo .dp-bars i:last-child { background: #b9f7d7; }
  .notchtempo .dp-player {
    display: grid; grid-template-columns: 36px minmax(0, 1fr) auto; gap: 9px; align-items: center;
    padding: 10px; min-height: 68px; border-radius: 14px;
    border: 1px solid #fff1d51a; background: #fff1d50b;
  }
  .notchtempo button.dp-cover {
    display: grid; place-items: center; height: 36px; width: 36px;
    border-radius: 9px; color: #ffe0bf; background: #c275543e;
  }
  .notchtempo .dp-service { color: #eac6a9; font-size: 9px; font-weight: 650; line-height: 1.2; }
  .notchtempo .dp-track, .notchtempo .dp-artist { overflow: hidden; white-space: nowrap; text-overflow: ellipsis; }
  .notchtempo .dp-track { font-size: 12px; font-weight: 650; }
  .notchtempo .dp-artist { color: #b5bdc9; font-size: 10px; }
  .notchtempo .dp-controls { display: flex; align-items: center; gap: 4px; }
  .notchtempo button {
    display: grid; place-items: center; width: 29px; height: 32px;
    padding: 0; border: 0; border-radius: 8px; color: #f5f4f1;
    background: transparent; font: inherit; cursor: pointer;
  }
  .notchtempo button:hover:not(:disabled) { background: #ffffff1e; }
  .notchtempo button:focus-visible { outline: 2px solid #c5f5dd; outline-offset: 2px; }
  .notchtempo button:disabled { opacity: .4; cursor: default; }
  .notchtempo .dp-primary { color: #211b18; background: #f5d2b4; }
  .notchtempo .dp-primary:hover:not(:disabled) { background: #ffe3cc; }
  .notchtempo .dp-text-button { width: auto; padding: 0 8px; font-size: 11px; background: #ffffff12; }
`;

const iconPaths = {
  note: "M9 16V5l11-2v11M9 16c0 1.1-1.4 2-3 2s-3-.9-3-2 1.4-2 3-2 3 .9 3 2Zm11-2c0 1.1-1.4 2-3 2s-3-.9-3-2 1.4-2 3-2 3 .9 3 2Z",
  previous: "M5 5h2v10H5zM15 5v10L7 10z",
  play: "M7 4.5v11l9-5.5z",
  pause: "M6 5h3v10H6zM11 5h3v10h-3z",
  next: "M13 5h2v10h-2zM5 5l8 5-8 5z"
};

const icon = (name, filled = false) =>
  h("svg", {
    viewBox: name === "note" ? "0 0 24 20" : "0 0 21 20",
    width: filled ? 16 : 19, height: filled ? 16 : 19,
    fill: filled ? "currentColor" : "none", stroke: filled ? "none" : "currentColor",
    strokeWidth: 1.6, strokeLinecap: "round", strokeLinejoin: "round", "aria-hidden": true
  }, h("path", { d: iconPaths[name] }));

function metric(kind, label, value, unit, percent, detail, dial = {}) {
  const fill = Math.min(100, Math.max(0, percent));
  const clickable = Boolean(dial.onClick);
  return h("div", { className: "dp-metric dp-" + kind },
    h("div", {
      className: "dp-dial" + (fill > 0 ? " dp-has-fill" : ""),
      style: dial.style || { "--dp-fill": fill + "%", "--dp-angle": fill * 3.6 + "deg" },
      title: clickable ? undefined : dial.title
    },
      h("div", { className: "dp-dial-text", "aria-hidden": clickable || undefined },
        h("div", { className: "dp-label" }, label),
        h("div", { className: "dp-value" }, value, unit && h("span", { className: "dp-unit" }, unit))),
      clickable && h("button", {
        className: "dp-dial-action", type: "button", onClick: dial.onClick,
        "aria-label": [label, String(value), unit].filter(Boolean).join(" "),
        "aria-expanded": dial.expanded, title: dial.title
      })),
    detail && h("div", { className: "dp-detail" }, detail));
}

const coreColor = tier => tier === "E" ? "var(--dp-cpu-secondary-color)" : "var(--dp-cpu-primary-color)";
const ghz = mhz => (mhz / 1000).toFixed(2) + " GHz";

function cpuAngles(cpu, tiers) {
  const total = Number.isFinite(cpu) ? Math.min(100, Math.max(0, cpu)) : 0;
  const efficiencyTier = tiers.find(item => item.tier === "E");
  const secondary = efficiencyTier && efficiencyTier.contribution;
  const primary = Number.isFinite(secondary) ? Math.max(0, total - secondary) : total;
  return {
    "--dp-cpu-primary": primary * 3.6 + "deg", "--dp-cpu-total": total * 3.6 + "deg",
    "--dp-start": coreColor(primary > 0 ? "P" : "E"),
    "--dp-end": coreColor(primary < total ? "E" : "P")
  };
}

function clockReadings(tiers) {
  if (!tiers.length) return "频率不可用";
  const labels = { E: "能效核", P: "性能核", S: "超性能核" };
  const ordered = [...tiers].sort((a, b) => Number(a.tier === "E") - Number(b.tier === "E"));
  return ordered.map(({ tier, mhz, idle, contribution }) => {
    const reading = Number.isFinite(mhz) ? ghz(mhz) : (idle ? "闲置" : "—");
    const usage = Number.isFinite(contribution) ? contribution.toFixed(1) + "% · " : "";
    return h("span", { key: tier, style: { "--dp-core-color": coreColor(tier) } },
      (labels[tier] || "CPU") + " " + usage + reading);
  });
}

function coreList(cores) {
  const tierNumbers = {};
  return h("ul", { className: "dp-core-list", "aria-label": "各核心占用率与频率" }, cores.map(core => {
    const tier = core.tier || "";
    tierNumbers[tier] = (tierNumbers[tier] || 0) + 1;
    const label = tier ? tier + " 核 " + tierNumbers[tier] : core.id;
    const usage = Number.isFinite(core.percent) ? Math.round(core.percent) + "%" : "—";
    const frequency = Number.isFinite(core.mhz) ? ghz(core.mhz) : "—";
    return h("li", { key: core.id, style: { "--dp-core-color": coreColor(tier) } },
      h("span", null, label), h("span", null, usage), h("small", null, frequency));
  }));
}

const playerButton = (action, label, glyph, disabled, onAction, className) =>
  h("button", {
    type: "button", title: label, "aria-label": label, disabled, className, "data-symbol": glyph,
    onClick: () => onAction(action)
  }, glyph ? icon(glyph, true) : label);

const musicLabels = {
  loading: ["正在读取", ""],
  closed: ["音乐未打开", ""],
  stopped: ["暂无播放", "在音乐中选择歌曲或歌单"],
  denied: ["需要自动化权限", "在系统设置中允许控制音乐"],
  unavailable: ["暂时无法读取", "检查音乐是否可正常播放"]
};

const outputKinds = {
  headphones: "耳机", speaker: "扬声器", display: "显示器音频",
  bluetooth: "蓝牙音频", airplay: "AirPlay", device: "音频设备"
};

function outputLabel(route, airPlay) {
  const local = airPlay && !airPlay.local ? [] : (route && route.devices) || [];
  const devices = airPlay ? local.concat(airPlay.remote.map(name => ({ name, kind: "airplay" }))) : local;
  if (!devices.length) return "";

  const names = devices.map(({ kind, name }) => {
    const label = outputKinds[kind] || outputKinds.device;
    if (!name) return label;
    return name.includes(label) ? name : label + " · " + name;
  });
  const usesSystemOutput = !airPlay && route && route.source === "system";
  return (usesSystemOutput ? "系统输出 · " : "输出 · ") + [...new Set(names)].join(" ＋ ");
}

function player(music, busy, onAction, route) {
  const qq = music.player === "com.tencent.QQMusicMac";
  const service = qq ? "QQ 音乐" : "Apple Music";
  const openLabel = "打开 " + service;
  const playing = music.status === "playing";
  const hasTrack = playing || music.status === "paused";
  const artwork = hasTrack && music.artwork && music.artwork.startsWith("data:image/jpeg;base64,")
    ? music.artwork : null;
  const qqLabels = {
    closed: ["QQ 音乐未打开", ""],
    stopped: ["QQ 音乐", "选择歌曲或继续播放"],
    permission: [music.active ? "QQ 音乐正在播放" : "QQ 音乐", "请允许 NotchTempo 控制"],
    settingsError: ["QQ 音乐需要授权", "请从菜单栏打开控制设置"],
    qqUnavailable: ["QQ 音乐", "请打开播放窗口后重试"]
  };
  const [title, artist] = hasTrack
    ? [music.title || service, [music.artist, music.album].filter(Boolean).join(" · ")]
    : ((qq && qqLabels[music.status]) || musicLabels[music.status] || musicLabels.unavailable);
  const output = outputLabel(music.route || route, music.airPlay);

  let buttons = null;
  if (music.status === "closed" || music.status === "qqUnavailable") {
    buttons = playerButton("open", qq ? "打开 QQ 音乐" : "打开音乐", null, busy, onAction, "dp-text-button");
  } else if (qq && (music.needsAccess || music.status === "permission" || music.status === "settingsError")) {
    buttons = playerButton("authorize", "打开设置", null, busy, onAction, "dp-text-button");
  } else if (hasTrack || music.status === "stopped") {
    buttons = [
      playerButton("previous", "上一首", "previous", busy || !(music.canPrevious ?? hasTrack), onAction),
      playerButton("toggle", playing ? "暂停" : "播放", playing ? "pause" : "play", busy || music.canToggle === false, onAction, "dp-primary"),
      playerButton("next", "下一首", "next", busy || !(music.canNext ?? hasTrack), onAction)
    ];
  }

  return h("section", { className: "dp-player", "data-player": qq ? "qq" : "apple", "aria-label": service },
    h("button", { type: "button", className: "dp-cover", title: openLabel, disabled: music.status === "loading",
      "data-artwork": artwork ? "yes" : null, "aria-label": openLabel, onClick: () => onAction("open") },
      artwork ? h("img", { src: artwork, alt: "", draggable: "false" }) : icon("note")),
    h("div", { "aria-live": "polite" },
      h("div", { className: "dp-service" }, service),
      h("div", { className: "dp-track", title }, title),
      artist && h("div", { className: "dp-artist", title: artist }, artist),
      output && h("div", { className: "dp-output", title: output }, output)),
    h("div", { className: "dp-controls" },
      Array.isArray(buttons) ? buttons[0] : buttons,
      Array.isArray(buttons) && buttons[1],
      Array.isArray(buttons) && buttons[2]));
}

function card(state, onAction, openActivityMonitor) {
  const { cpu, coreUsage = [], cpuTiers = [], memory, power } = state.metrics;
  const hasCPU = Number.isFinite(cpu);
  const memoryPercent = memory ? 100 * memory.usedBytes / memory.totalBytes : null;
  const gib = bytes => (bytes / (1024 ** 3)).toFixed(1);
  const bars = Array(28 - state.history.length).fill(null).concat(state.history);
  const cpuDetail = {
    style: cpuAngles(cpu, cpuTiers),
    expanded: coreUsage.length ? state.showCores : undefined,
    onClick: coreUsage.length ? () => onAction("cores") : undefined,
    title: !coreUsage.length ? undefined : state.showCores ? "收起各核心数据" : "展开各核心数据"
  };

  return h("section", { className: "notchtempo", "aria-label": "桌面监控" },
    h("style", null, css),
    h("div", { className: "dp-grid" },
      metric("cpu", "CPU", hasCPU ? Math.round(cpu) : "—", hasCPU && "%", hasCPU ? cpu : 0,
        null, cpuDetail),
      metric("memory", "内存", memory ? Math.round(memoryPercent) : "—", memory && "%", memoryPercent,
        memory ? gib(memory.usedBytes) + " / " + gib(memory.totalBytes) + " GiB" : "暂无读数",
        { onClick: openActivityMonitor, title: openActivityMonitor ? "打开活动监视器" : undefined }),
      metric("power", "功耗", power ? power.watts.toFixed(1) : "—", power && "W",
        power ? 100 * power.watts / powerScaleWatts : 0, null,
        { title: !power ? "功耗读数暂不可用" : power.source === "battery" ? "电池放电功率" : "整机负载功耗" })),
    state.showCores && coreUsage.length > 0 && h("section", { className: "dp-cpu-details", "aria-label": "CPU 明细" },
      h("div", { className: "dp-cpu-legend", title: "百分比为各类核心对 CPU 总占用率的贡献" }, clockReadings(cpuTiers)),
      coreList(coreUsage)),
    h("div", { className: "dp-chart" + (state.metricsError ? " dp-error" : "") },
      h("div", { className: "dp-chart-label" },
        h("span", null, state.metricsError ? "系统采样失败" : "CPU 近 84 秒"),
        h("span", null, "100%")),
      h("div", { className: "dp-bars", "aria-hidden": true },
        bars.map((value, index) => h("i", {
          key: index, style: { height: value === null ? "0" : Math.max(4, value) + "%" }
        })))),
    player(state.music, state.busy, onAction, state.output));
}

export const render = (state, dispatch, openActivityMonitor, requestQQAccess) => card(state, action => {
  if (action === "cores") dispatch({ type: "toggleCores" });
  else if (action === "authorize" && requestQQAccess) requestQQAccess();
  else control(action, dispatch);
}, openActivityMonitor);
