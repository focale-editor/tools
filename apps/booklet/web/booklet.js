// The demo uses the same file pipeline as a dropped document.
document.getElementById("example").addEventListener("click", async () => {
  try {
    const response = await fetch("example.pdf");
    if (!response.ok) throw new Error("Missing example");
    deliver([new File([await response.blob()], "Focale.pdf", { type: "application/pdf" })]);
  } catch {
    failed();
  }
});

// Starting a worker takes longer than rendering most sides, so keep a single one.
let renderer;

// Render only the selected imposed side. Never insert PDF markup into the DOM.
window.bookletHost = {};
window.bookletHost.render = async (data) => {
  const base = new URL("pdfjs/", document.baseURI);
  const pdf = await import(new URL("pdf.min.mjs", base));
  pdf.GlobalWorkerOptions.workerSrc = new URL("pdf.worker.min.mjs", base).href;
  renderer ??= new pdf.PDFWorker();
  const task = pdf.getDocument({
    data, worker: renderer, isEvalSupported: false, useSystemFonts: false, enableXfa: false,
    cMapUrl: new URL("cmaps/", base).href, cMapPacked: true,
    standardFontDataUrl: new URL("standard_fonts/", base).href,
    wasmUrl: new URL("wasm/", base).href,
    iccUrl: new URL("iccs/", base).href,
    maxImageSize: 48000000, stopAtErrors: true,
  });
  try {
    const doc = await task.promise;
    const page = await doc.getPage(1);
    const { width, height } = page.getViewport({ scale: 1 });
    const viewport = page.getViewport({ scale: 1440 / Math.max(width, height) });
    const canvas = document.createElement("canvas");
    canvas.width = Math.ceil(viewport.width);
    canvas.height = Math.ceil(viewport.height);
    await page.render({ canvas, viewport, annotationMode: pdf.AnnotationMode.DISABLE }).promise;
    const blob = await new Promise((resolve) => canvas.toBlob(resolve));
    return new Uint8Array(await blob.arrayBuffer());
  } finally {
    await task.destroy();
  }
};
