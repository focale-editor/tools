// The picker and the drop target work even on a cold cache. Load Flutter on demand.
const workspace = document.querySelector("#workspace");
const input = document.querySelector("#input");
const empty = document.querySelector("#empty");
const loading = document.querySelector("#loading");
const host = document.querySelector("#host");
let receive,
  pending = [],
  started = false;

function failed() {
  loading.textContent = loading.dataset.error;
  loading.hidden = false;
}

function deliver(files) {
  workspace.classList.remove("over");
  if (!files.length) return;
  if (receive) {
    receive(files);
    return;
  }
  pending.push(...files);
  if (started) return;
  started = true;
  loading.hidden = false;
  const script = document.createElement("script");
  script.src = "flutter_bootstrap.js";
  script.onerror = failed;
  document.head.appendChild(script);
  setTimeout(() => {
    if (!receive) failed();
  }, 60000);
}

window.convertHost = {
  async pdf(bytes, limit, edge) {
    const { render } = await import("./document.mjs");
    return render(bytes, limit, edge);
  },
  failed,
  attach(callback) {
    receive = callback;
    receive(pending);
    pending = [];
    loading.hidden = true;
    if (window.matchMedia("(max-width: 850px)").matches) {
      workspace.scrollIntoView({ block: "start" });
    }
  },
  display(active) {
    empty.hidden = active;
    host.classList.toggle("waiting", !active);
  },
  choose() {
    input.click();
  },
};

document.querySelector("#pick").addEventListener("click", () => input.click());
input.addEventListener("change", () => {
  deliver(Array.from(input.files));
  input.value = "";
});
document.addEventListener("dragover", (event) => {
  if (!event.dataTransfer.types.includes("Files")) return;
  event.preventDefault();
  workspace.classList.add("over");
});
document.addEventListener("dragleave", (event) => {
  if (!event.relatedTarget) workspace.classList.remove("over");
});
document.addEventListener("drop", (event) => {
  event.preventDefault();
  deliver(Array.from(event.dataTransfer.files));
});
document.addEventListener("paste", (event) => {
  if (event.clipboardData?.files.length)
    deliver(Array.from(event.clipboardData.files));
});
const formatInfo = document.querySelector("#formats");
function showFormats() {
  if (location.hash === "#formats") formatInfo.open = true;
}
window.addEventListener("hashchange", showFormats);
showFormats();
