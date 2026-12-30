// Keep the optional PDF renderer out of the shared picker.
window.convertHost = {
  async pdf(bytes, limit, edge) {
    const { render } = await import("./document.mjs");
    return render(bytes, limit, edge);
  },
};
