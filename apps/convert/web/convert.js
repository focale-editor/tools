// Only the compatibility PDF of an Illustrator file is interpreted.
window.convertHost = {
  async pdf(bytes, maxPixels, edge) {
    const { renderPage } = await import(new URL("pdfjs/render.mjs", document.baseURI));
    // PDF.js transfers its input buffer. Preserve the caller's view for previews.
    return renderPage(bytes.slice(), {
      maxPixels,
      edge,
      read(canvas) {
        const { width, height } = canvas;
        const { data } = canvas.getContext("2d").getImageData(0, 0, width, height);
        return [new Uint8Array(data.buffer), width, height];
      },
    });
  },
};
