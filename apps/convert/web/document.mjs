// Only the compatibility PDF of an Illustrator file is interpreted.
import { getDocument, GlobalWorkerOptions } from "./pdfjs/pdf.min.mjs";

const asset = path => new URL("./pdfjs/" + path, import.meta.url).href;
GlobalWorkerOptions.workerSrc = asset("pdf.worker.min.mjs");

export async function render(bytes, maxPixels, edge) {
  // PDF.js transfers its input buffer. Preserve the caller's view for previews.
  const task = getDocument({
    data: bytes.slice(),
    cMapUrl: asset("cmaps/"), cMapPacked: true,
    standardFontDataUrl: asset("standard_fonts/"),
    wasmUrl: asset("wasm/"), iccUrl: asset("iccs/"),
    maxImageSize: maxPixels, stopAtErrors: true,
    isEvalSupported: false, enableXfa: false,
  });
  const canvas = document.createElement("canvas");
  let timer;
  try {
    const timeout = new Promise((_, reject) => {
      timer = setTimeout(() => reject(new Error("PDF timeout")), 45000);
    });
    const doc = await Promise.race([task.promise, timeout]);
    const page = await Promise.race([doc.getPage(1), timeout]);
    const box = page.getViewport({ scale: 1 });
    const scale = edge ? edge / Math.max(box.width, box.height) : 96 / 72;
    const viewport = page.getViewport({ scale });
    const w = Math.ceil(viewport.width), h = Math.ceil(viewport.height);
    if (!(w > 0 && h > 0 && w <= 16384 && h <= 16384 && w*h <= maxPixels)) {
      throw new Error("Page too large");
    }
    canvas.width = w;
    canvas.height = h;
    const context = canvas.getContext("2d", { willReadFrequently: true });
    await Promise.race([page.render({ canvas, canvasContext: context, viewport }).promise, timeout]);
    return [new Uint8Array(context.getImageData(0, 0, w, h).data.buffer), w, h];
  } finally {
    clearTimeout(timer);
    await task.destroy();
    canvas.width = canvas.height = 0;
  }
}
