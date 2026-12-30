// Installed next to PDF.js in the distributions that display PDF pages.
import {
  AnnotationMode,
  getDocument,
  GlobalWorkerOptions,
  PDFWorker,
} from "./pdf.min.mjs";

const asset = (path) => new URL(path, import.meta.url).href;
GlobalWorkerOptions.workerSrc = asset("pdf.worker.min.mjs");

// Starting a worker takes longer than rendering most pages, so keep a single one.
let worker;

/**
 * Renders the first page, then returns what `read` extracts from its canvas.
 *
 * PDF.js takes ownership of `data`. `edge` sets the longest side in pixels.
 * Without it the page is rendered at 96 dpi. A stalled file is abandoned.
 */
export async function renderPage(
  data,
  { maxPixels, edge, read, useSystemFonts = true, annotations = true },
) {
  const active = (worker ??= new PDFWorker());
  const task = getDocument({
    data, worker: active, useSystemFonts, isEvalSupported: false, enableXfa: false,
    cMapUrl: asset("cmaps/"), cMapPacked: true,
    standardFontDataUrl: asset("standard_fonts/"),
    wasmUrl: asset("wasm/"), iccUrl: asset("iccs/"),
    maxImageSize: maxPixels, stopAtErrors: true,
  });
  const canvas = document.createElement("canvas");
  let timer;
  const timeout = new Promise((_, reject) => {
    timer = setTimeout(() => {
      // The next page must not wait for the job that is stuck in this worker.
      if (worker === active) worker = undefined;
      active.destroy();
      reject(new Error("PDF timeout"));
    }, 45000);
  });
  try {
    const document = await Promise.race([task.promise, timeout]);
    const page = await Promise.race([document.getPage(1), timeout]);
    const box = page.getViewport({ scale: 1 });
    const scale = edge ? edge / Math.max(box.width, box.height) : 96 / 72;
    const viewport = page.getViewport({ scale });
    const width = Math.ceil(viewport.width), height = Math.ceil(viewport.height);
    if (!(width > 0 && height > 0 && width <= 16384 && height <= 16384 && width * height <= maxPixels)) {
      throw new Error("Page too large");
    }
    canvas.width = width;
    canvas.height = height;
    const annotationMode = annotations ? AnnotationMode.ENABLE : AnnotationMode.DISABLE;
    await Promise.race([page.render({ canvas, viewport, annotationMode }).promise, timeout]);
    return await read(canvas);
  } finally {
    clearTimeout(timer);
    await task.destroy();
    canvas.width = canvas.height = 0;
  }
}
