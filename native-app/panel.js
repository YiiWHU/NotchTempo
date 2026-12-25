const bridge = window.webkit.messageHandlers.pulse;
const root = document.getElementById("pulse");
let state = initialState;
let timer = null;
function playerRequest(action) {
  const player = state.music.player;
  return bridge.postMessage({ op: "music", action, player: player || null })
    .then(result => JSON.stringify(result));
}

function run(shellCommand) {
  // Translate the existing widget's fixed commands to a small native message protocol.
  if (shellCommand === widget + "/metrics") return bridge.postMessage({ op: "metrics" });
  if (shellCommand === readMusic + " status") return playerRequest("status");
  for (const [action, command] of Object.entries(commands)) {
    if (command === shellCommand) return playerRequest(action);
  }
  return Promise.reject(new Error("Unsupported command"));
}

async function openQQSettings() {
  const music = state.music;
  try {
    await playerRequest("authorize");
  } catch (error) {
    console.error(error);
    if (state.music === music) dispatch({ type: "music", data: { ...music, status: "settingsError" } });
  }
}

function draw() {
  const next = render(state, dispatch, openActivityMonitor, openQQSettings);
  if (root.firstChild) patchNode(root.firstChild, next);
  else root.append(next);
}

function openActivityMonitor() {
  bridge.postMessage({ op: "activityMonitor" }).catch(error => console.error(error));
}

function dispatch(event) {
  state = updateState(event, state);
  draw();
}

window.applyPulseCover = (token, image) => {
  if (timer === null || !token || state.music.artID !== token) return;
  state = { ...state, music: { ...state.music, artwork: image } };
  draw();
};

window.resetPulsePlayer = () => {
  dispatch({ type: "music", data: initialState.music });
};

window.setPulseVisible = visible => {
  if (visible && timer === null) {
    // Only the music bar needs a short interval. Keep CPU sampling at 3s.
    let elapsed = 0;
    timer = window.setInterval(() => {
      elapsed += 1000;
      if (elapsed >= refreshFrequency) {
        elapsed = 0;
        command(dispatch);
      } else pollMusic(dispatch);
    }, 1000);
    command(dispatch);
  } else if (!visible && timer !== null) {
    window.clearInterval(timer);
    timer = null;
    state = { ...state, history: [], showCores: false,
      music: actionPending ? state.music : { status: "loading", player: state.music.player } };
    draw();
  }
};

let reportedHeight = 0;
function reportSize() {
  const height = Math.ceil(root.getBoundingClientRect().height);
  if (height === reportedHeight) return;
  reportedHeight = height;
  bridge.postMessage({ op: "size", height });
}

window.addEventListener("keydown", event => {
  if (event.key === "Escape") bridge.postMessage({ op: "hide" });
});

draw();
new ResizeObserver(reportSize).observe(root);
reportSize();
