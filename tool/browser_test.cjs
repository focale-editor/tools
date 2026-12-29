// Exercise the built distribution, including the locally hosted PDF renderer.
const { chromium } = require("playwright");
const assert = require("node:assert/strict");
const fs = require("node:fs/promises");
const origin = process.env.BOOKLET_ORIGIN || "http://127.0.0.1:8770";

async function check(browser) {
  const page = await browser.newPage({
    locale: "zh-TW",
    viewport: { width: 1366, height: 980 },
    acceptDownloads: true,
  });
  const errors = [];
  page.on("pageerror", (e) => errors.push(e.message));
  page.on("request", (req) => {
    const url = new URL(req.url());
    if (!["blob:", "data:"].includes(url.protocol) &&
        (url.origin !== new URL(origin).origin || req.method() !== "GET")) {
      errors.push(req.method() + " " + req.url());
    }
  });
  page.on("response", (response) => {
    if (response.status() >= 400) errors.push(response.url());
  });
  // Track successful renders, without substituting a preview or bypassing the worker.
  await page.addInitScript(() => {
    // Keep the PDF worker reachable to simulate a crash.
    window.Worker = class extends Worker {
      constructor(url, options) {
        super(url, options);
        if (String(url).includes("booklet_worker")) window.pdfWorker = this;
      }
    };
    document.addEventListener("DOMContentLoaded", () => {
      if (!window.bookletHost) return;
      const render = window.bookletHost.render;
      window.renders = 0;
      window.bookletHost.render = async (pdf) => {
        const png = await render(pdf);
        if (png.length > 1000) window.renders++;
        return png;
      };
    });
  });
  const button = (name) => page.getByRole("button", { name, exact: true });
  async function press(target) {
    if (typeof target === "string") target = button(target);
    await target.waitFor({ timeout: 8000 });
    await target.scrollIntoViewIfNeeded();
    const box = await target.boundingBox();
    assert.ok(box);
    await page.mouse.click(box.x + box.width / 2, box.y + box.height / 2);
  }
  async function select(field, choice) {
    await press(page.getByRole("textbox", { name: field, exact: true }));
    await press(page.getByRole("radio", { name: choice, exact: true }));
    await page.getByRole("radio", { name: choice, exact: true }).waitFor({ state: "hidden" });
  }
  async function inspect(label) {
    const before = await page.evaluate(() => window.renders);
    await press(label);
    await page.waitForFunction((n) => window.renders > n, before);
  }
  async function save(label, filename) {
    const [download] = await Promise.all([
      page.waitForEvent("download", { timeout: 10000 }),
      press(label),
    ]);
    assert.equal(download.suggestedFilename(), filename);
    if (process.env.BOOKLET_OUTPUT)
      await download.saveAs(process.env.BOOKLET_OUTPUT + "/" + filename);
    return fs.readFile(await download.path(), "latin1");
  }
  async function download(label, filename, count) {
    const pdf = await save(label, filename);
    assert.ok(pdf.startsWith("%PDF-"));
    assert.equal(pdf.match(/\/Type\s*\/Page\b/g)?.length, count);
    assert.ok(pdf.includes("/Form"));
    return pdf;
  }
  try {
    await page.goto(origin + "/?ref=test#formats");
    await page.waitForURL(origin + "/zh-Hant/?ref=test#formats");
    const menu = page.locator(".locale summary");
    await menu.click();
    await page.locator('a[hreflang="fr"]').click();
    await page.waitForURL(origin + "/fr/");
    await page.locator("footer a:last-child").click();
    await page.waitForURL(origin + "/fr/notices/");
    assert.equal(await page.locator("flutter-view").count(), 0);
    assert.equal(await page.locator(".source-actions .primary-action").getAttribute("href"),
      "https://github.com/focale-editor/booklet");
    await page.goto(origin + "/");
    await page.waitForURL(origin + "/fr/");
    await page.locator(".routes a").first().click();
    await page.waitForURL(origin + "/fr/a3-to-a4/");
    const title = await page.title();
    await page.locator("#example").click();
    await page.locator("flt-semantics-placeholder").evaluate((el) => el.click());
    await button("Télécharger le PDF").waitFor();
    await page.waitForFunction(() => window.renders >= 1);
    assert.equal(await page.title(), title);
    const pdf = await download("Télécharger le PDF", "Focale-booklet.pdf", 4);
    assert.match(pdf, /1190\.55/);
    assert.ok(pdf.includes("(Alpes)"));
    await press("Verso");
    await page.waitForFunction(() => window.renders >= 2);
    await press("Feuille suivante");
    await page.waitForFunction(() => window.renders >= 3);
    await press("Feuille d’essai");
    await download("Télécharger le PDF", "Focale-test.pdf", 2);
    await press("Retour au document");
    await select("Impression", "Recto verso manuel");
    await download("1 · Recto", "Focale-booklet-1-fronts.pdf", 2);
    await download("2 · Verso", "Focale-booklet-2-backs.pdf", 2);
    await press("Fermer le PDF");
    await page.locator("#empty").waitFor();
    await page.setViewportSize({ width: 390, height: 844 });
    await page.setInputFiles("#input", { name: "bad.pdf", mimeType: "application/pdf", buffer: Buffer.from("invalid") });
    await page.getByText(/Choisissez des PDF/).waitFor({ timeout: 5000 });
    assert.match(await page.locator("flutter-view").ariaSnapshot(), /Choisissez des PDF/);
    await press("Fermer le PDF");
    const before = await page.evaluate(() => window.renders);
    await page.setInputFiles("#input", "build/web/example.pdf");
    await page.waitForFunction((n) => window.renders > n, before);
    // Manual duplex persisted across sessions. Resetting keeps the A3 preset.
    await button("1 · Recto").waitFor();
    await press("Options avancées");
    await press("Réinitialiser");
    assert.match(await download("Télécharger le PDF", "example-booklet.pdf", 4), /1190\.55/);
    await press("Fermer le PDF");
    await page.locator("#empty").waitFor();
    await page.setViewportSize({ width: 1366, height: 980 });
    const buffer = await fs.readFile("build/web/example.pdf");
    const rendered = await page.evaluate(() => window.renders);
    await page.setInputFiles("#input", ["first.pdf", "second.pdf"].map(
      (name) => ({ name, mimeType: "application/pdf", buffer })
    ));
    await page.waitForFunction((n) => window.renders > n, rendered);
    await press(page.getByRole("textbox", { name: /Pages à inclure/ }));
    // Flutter transfers focus from the semantics node to the editing element
    // on the next frame. Wait for that handoff before pasting the selection.
    await page.waitForFunction(() =>
      ["INPUT", "TEXTAREA"].includes(document.activeElement?.tagName), null, { timeout: 5000 });
    await page.evaluate(() => new Promise(resolve =>
      requestAnimationFrame(() => requestAnimationFrame(() => resolve()))));
    await page.keyboard.insertText("1-4, +2, 8");
    await page.getByText(/Pages blanches · 3/).waitFor({ timeout: 5000 });
    await press("Reculer");
    await inspect("Lecture");
    await inspect("Feuille suivante");
    await page.getByText(/Vue 2 sur 9/).waitFor({ timeout: 5000 });
    await inspect("Feuilles");
    await select("Disposition", "4 pages par face");
    const four = await download("Télécharger le PDF", "second-booklet.pdf", 4);
    assert.match(four, /841\.88/);
    await select("Disposition", "8 pages par face");
    await download("Télécharger le PDF", "second-booklet.pdf", 2);
    await select("Pliage", "8 pages max. par cahier");
    await press("Options avancées");
    await press("Impression");
    await press(page.getByRole("checkbox", { name: "Numéroter les pages" }));
    await press(page.getByRole("checkbox", { name: "Séparer les cahiers (ZIP)" }));
    const archive = await save("Télécharger le ZIP", "second-booklet.zip");
    assert.ok(archive.startsWith("PK\x03\x04"));
    assert.ok(archive.includes("signature-001.pdf"));
    assert.ok(archive.includes("signature-002.pdf"));
    await press("Retour");
    await select("Disposition", "Mini-zine · 8 pages");
    // The select popup can close one frame before Flutter updates the preview controls.
    await button("Verso").waitFor({ state: "detached", timeout: 5000 });
    const zines = await download("Télécharger le PDF", "second-booklet.pdf", 2);
    assert.ok(zines.includes("-1 0 0 -1"));
    const preferences = await page.evaluate(() => localStorage.getItem("focale-booklet.print.v1"));
    assert.equal(JSON.parse(preferences).mode, "zine");
    assert.doesNotMatch(preferences, /first|second|1-4|range|sections/);
    await page.evaluate(() => window.pdfWorker.dispatchEvent(new ErrorEvent("error")));
    await page.getByText(/vos PDF ont été fermés/).waitFor({ timeout: 5000 });
    await press("Fermer le PDF");
    await page.locator("#empty").waitFor();
    const reopened = await page.evaluate(() => window.renders);
    await page.setInputFiles("#input", "build/web/example.pdf");
    await page.waitForFunction((n) => window.renders > n, reopened);
    assert.equal(await page.title(), title);
    assert.deepEqual(errors, []);
    console.log("Verified local previews, print preferences, merged PDFs, signatures, zines and downloads.");
  } catch (error) {
    console.error(errors, await page.locator("body").ariaSnapshot());
    throw error;
  }
}

(async () => {
  const browser = await chromium.launch({ executablePath: process.env.CHROME });
  try {
    await check(browser);
  } finally {
    await browser.close();
  }
})();
