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

// Render only the selected imposed side. Never insert PDF markup into the DOM.
window.bookletHost = {
  async render(data) {
    const { renderPage } = await import(new URL("pdfjs/render.mjs", document.baseURI));
    return renderPage(data, {
      maxPixels: 48000000,
      edge: 1440,
      useSystemFonts: false,
      annotations: false,
      async read(canvas) {
        const blob = await new Promise((resolve) => canvas.toBlob(resolve));
        return new Uint8Array(await blob.arrayBuffer());
      },
    });
  },
};
