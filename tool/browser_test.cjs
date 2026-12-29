// Run with Playwright and a local release build. Set EDITOR_ORIGIN to exercise
// the optional, separately built Focale Web handoff.
const { chromium } = require("playwright");
const assert = require("node:assert/strict");
const fs = require("node:fs/promises");
const os = require("node:os");
const path = require("node:path");
const zlib = require("node:zlib");
const origin = process.env.CONVERT_ORIGIN || "http://127.0.0.1:8768";
const editorOrigin = process.env.EDITOR_ORIGIN;
const source = {
  name: "mark.svg",
  mimeType: "image/svg+xml",
  buffer: Buffer.from(
    '<svg xmlns="http://www.w3.org/2000/svg" width="160" height="96"><path d="M22 18h90v60H22Z"/><circle fill="white" cx="70" cy="48" r="15"/></svg>',
  ),
};

/** Encodes a detailed picture that keeps the AVIF encoder busy for a while. */
function detailedPng(width, height, { depth = 8, exif = false } = {}) {
  const stride = width * 3 * (depth / 8) + 1;
  const rows = Buffer.alloc(stride * height);
  for (let i = 0; i < rows.length; i++)
    rows[i] = i % stride ? (i * 2654435761) >>> 27 : 0;
  const chunk = (type, data) => {
    const body = Buffer.concat([Buffer.from(type), data]);
    const size = Buffer.alloc(4);
    const sum = Buffer.alloc(4);
    size.writeUInt32BE(data.length);
    sum.writeUInt32BE(zlib.crc32(body));
    return Buffer.concat([size, body, sum]);
  };
  const header = Buffer.from([0, 0, 0, 0, 0, 0, 0, 0, depth, 2, 0, 0, 0]);
  header.writeUInt32BE(width);
  header.writeUInt32BE(height, 4);
  return Buffer.concat([
    Buffer.from("89504e470d0a1a0a", "hex"),
    chunk("IHDR", header),
    ...(exif ? [chunk("eXIf", Buffer.from("49492a0008000000000000000000", "hex"))] : []),
    chunk("IDAT", zlib.deflateSync(rows)),
    chunk("IEND", Buffer.alloc(0)),
  ]);
}

async function checkLanguages(browser) {
  const page = await browser.newPage({
    locale: "zh-TW",
    viewport: { width: 390, height: 844 },
  });
  await page.goto(origin + "/?ref=test#formats");
  await page.waitForURL(origin + "/zh-Hant/?ref=test#formats");
  const menu = page.locator(".locale summary");
  await menu.click();
  await page.keyboard.press("Escape");
  assert.equal(await page.locator(".locale").getAttribute("open"), null);
  await menu.click();
  await page.locator('a[hreflang="fr"]').click();
  await page.waitForURL(origin + "/fr/");
  await page.goto(origin + "/");
  await page.waitForURL(origin + "/fr/");
  await page.locator("footer a:last-child").click();
  await page.waitForURL(origin + "/fr/notices/");
  await menu.click();
  await page.locator('a[hreflang="ja"]').click();
  await page.waitForURL(origin + "/ja/notices/");
  assert.equal(await page.locator("flutter-view").count(), 0);
  const repository = page.getByRole("link", { name: "Github", exact: true });
  assert.equal(
    await repository.getAttribute("href"),
    "https://github.com/focale-editor/convert",
  );
  assert.equal(await page.locator("a[download]").count(), 0);
  // An explicit choice also applies to a link opened in a new tab.
  await page.goto(origin + "/fr/");
  await menu.click();
  const [tab] = await Promise.all([
    page.context().waitForEvent("page"),
    page.locator('a[hreflang="en"]').click({ modifiers: ["ControlOrMeta"] }),
  ]);
  await tab.waitForLoadState();
  assert.equal(await tab.evaluate(() => document.documentElement.lang), "en");
  await tab.close();
  await page.close();
}

async function check(browser, directory) {
  const page = await browser.newPage({
    viewport: { width: 1366, height: 960 },
    acceptDownloads: true,
  });
  const errors = [];
  page.on("pageerror", (error) => errors.push(error.message));
  page.on("request", (req) => {
    if (
      !["blob:", "data:"].includes(new URL(req.url()).protocol) &&
      (new URL(req.url()).origin !== new URL(origin).origin ||
        req.method() !== "GET")
    )
      errors.push(req.method() + " " + req.url());
  });
  const fallbacks = [];
  page.on("response", (response) => {
    if (response.status() >= 400)
      errors.push(response.status() + " " + response.url());
    else if (/\/fallback\/noto/.test(response.url()))
      fallbacks.push(response.url());
  });
  const button = (name) => page.getByRole("button", { name, exact: true });
  async function press(name) {
    const target = button(name);
    await target.waitFor();
    await target.scrollIntoViewIfNeeded();
    const bounds = await target.boundingBox();
    assert.ok(bounds);
    await page.mouse.click(
      bounds.x + bounds.width / 2,
      bounds.y + bounds.height / 2,
    );
  }
  async function open(route, files) {
    await page.goto(origin + "/fr/" + route);
    assert.equal(await page.locator("flutter-view").count(), 0);
    const heading = await page.locator("h1").innerText();
    const title = await page.title();
    assert.equal(title, heading + " · Focale Convert");
    await page.setInputFiles("#input", files);
    await page.locator("flt-semantics-placeholder").evaluate((e) => e.click());
    await button("Convertir").waitFor();
    assert.equal(await page.title(), title);
    assert.equal(await page.locator("h1").innerText(), heading);
  }
  async function download(label = "Télécharger") {
    await press("Convertir");
    await button(label).waitFor();
    const [file] = await Promise.all([
      page.waitForEvent("download"),
      press(label),
    ]);
    const location = path.join(directory, file.suggestedFilename());
    await file.saveAs(location);
    return location;
  }
  async function checkOriginal(file, size) {
    await button("Modifier l’original dans Focale").waitFor();
    if (!editorOrigin) return;
    const [editor] = await Promise.all([
      page.waitForEvent("popup"),
      press("Modifier l’original dans Focale"),
    ]);
    await editor.waitForURL(editorOrigin + "/", { timeout: 60000 });
    await editor.waitForFunction(async ({ name, size }) => {
      const root = await navigator.storage.getDirectory();
      try {
        const store = await root.getDirectoryHandle("focale");
        const docs = await store.getDirectoryHandle("documents");
        for await (const dir of docs.values()) {
          for await (const entry of dir.values()) {
            if (
              entry.kind === "file" &&
              entry.name === name &&
              (await entry.getFile()).size === size
            )
              return true;
          }
        }
      } catch (error) {
        if (error.name !== "NotFoundError") throw error;
      }
      return false;
    }, { name: path.basename(file), size });
    await editor.close();
  }
  // Check real input headers, including a GIF whose extension is misleading.
  const animation = page.getByText("Seule la première image des animations est convertie.", { exact: true });
  const metadata = page.getByText("Les métadonnées sont supprimées.", { exact: true });
  const depth = page.getByText("La profondeur de couleur est réduite à 8 bits par canal.", { exact: true });
  const white = page.getByText("Les zones transparentes deviennent blanches.", { exact: true });
  const opaque = { name: "photo.png", mimeType: "image/png", buffer: detailedPng(8, 8) };
  await open("heic-to-jpg/", opaque);
  await download();
  for (const hint of [animation, metadata, depth, white]) assert.equal(await hint.count(), 0);
  assert.equal(await page.title(), "Convertir HEIC en JPEG · Focale Convert");
  await open("heic-to-jpg/", source);
  await white.waitFor();
  await press("PNG");
  await white.waitFor({ state: "detached" });
  await open("png-to-webp/", {
    ...opaque,
    buffer: detailedPng(8, 8, { depth: 16, exif: true }),
  });
  await depth.waitFor();
  await metadata.waitFor();
  assert.equal(await animation.count(), 0);
  const twoFrames = Buffer.from(
    "47494638396101000100800000ffffff000000" +
      "2c0000000001000100000202440100" +
      "2c00000000010001000002024c01003b",
    "hex",
  );
  await open("png-to-webp/", [opaque, { ...opaque, name: "animated.png", buffer: twoFrames }]);
  assert.equal(await animation.count(), 0);
  await press("PNG");
  await animation.waitFor();
  await press("Retirer animated.png");
  await animation.waitFor({ state: "detached" });
  assert.equal(await metadata.count(), 0);
  await open("png-to-webp/", { name: "two.gif", mimeType: "image/gif", buffer: twoFrames });
  const movie = await fs.readFile(await download());
  assert.equal(movie.toString("ascii", 8, 12), "WEBP");
  assert.equal(movie.toString("binary").split("ANMF").length - 1, 2);
  const huge = '<svg xmlns="http://www.w3.org/2000/svg" width="9000" height="9000"/>';
  await open("svg-to-png/", { ...source, buffer: Buffer.from(huge) });
  await press("Convertir");
  await page.locator('[aria-label*="image trop grande"]').first().waitFor();
  const icon =
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1000 600"><path d="M0 0h900v500H0Z"/></svg>';
  await open("svg-to-png/", {
    ...source,
    name: "한국어 漢字龍.svg",
    buffer: Buffer.from(icon),
  });
  const sized = await fs.readFile(await download());
  assert.equal(sized.readUInt32BE(16), 1000);
  assert.equal(sized.readUInt32BE(20), 600);
  assert.ok(fallbacks.length > 0);
  // Cancelling frees the codec worker, which must then accept another run.
  await open("png-to-webp/", {
    name: "large.png",
    mimeType: "image/png",
    buffer: detailedPng(3000, 2000),
  });
  await press("AVIF");
  await press("Convertir");
  await button("Annuler").waitFor();
  await page.waitForTimeout(1500);
  await press("Annuler");
  await button("Convertir").waitFor();
  await press("QOI");
  assert.equal(
    (await fs.readFile(await download())).toString("latin1", 0, 4),
    "qoif",
  );
  await open("svg-to-png/", source);
  const png = await download();
  const data = await fs.readFile(png);
  assert.equal(data.readUInt32BE(16), 160);
  assert.equal(data.readUInt32BE(20), 96);
  await open("png-to-svg/", png);
  const vector = await fs.readFile(await download(), "utf8");
  assert.match(vector, /<path /);
  assert.doesNotMatch(vector, /<image/);
  assert.equal(vector.match(/M/g).length, 2);
  await checkOriginal(png, data.length);
  const outputs = [];
  for (const name of [
    "HEIC", "AVIF", "WebP", "JXL", "TIFF", "QOI", "SVGZ", "GIF", "APNG",
    "BMP", "TGA", "EXR", "PSD", "PSB", "XCF", "PDF", "Focale", "FVector",
  ]) {
    await press(name);
    const file = await download();
    assert.equal(path.extname(file), "." + name.toLowerCase());
    outputs.push(file);
  }
  // An Illustrator document can carry a complete compatibility PDF.
  const ai = path.join(directory, "mark.ai");
  await fs.copyFile(path.join(directory, "mark.pdf"), ai);
  outputs.push(ai);
  await open("heic-to-jpg/", outputs);
  const zip = await fs.readFile(await download("Télécharger le ZIP"));
  assert.equal(zip.readUInt16LE(zip.length - 12), outputs.length);
  assert.ok(zip.includes(Buffer.from(`mark (${outputs.length}).jpg`)));
  await press("Tout effacer");
  await page.locator("#pick").waitFor();
  await page.setViewportSize({ width: 390, height: 844 });
  await page.setInputFiles("#input", png);
  await button("Convertir").waitFor();
  await page.locator("#workspace").scrollIntoViewIfNeeded();
  const jpg = await fs.readFile(await download());
  assert.equal(jpg.readUInt16BE(0), 0xffd8);
  // Check real multi-size containers in both directions. The original drawing
  // is vector artwork, so its declared CSS width must not cap icon resolution.
  for (const [extension, size] of [["ico", 256], ["icns", 1024]]) {
    await open(`png-to-${extension}/`, source);
    const file = await download();
    assert.equal(path.extname(file), "." + extension);
    const encoded = await fs.readFile(file);
    if (extension === "ico") {
      assert.equal(encoded.readUInt16LE(2), 1);
      assert.equal(encoded.readUInt16LE(4), 7);
      assert.equal(encoded[6 + 16 * 6], 0);
    } else {
      assert.equal(encoded.toString("ascii", 0, 4), "icns");
      assert.equal(encoded.readUInt32BE(4), encoded.length);
      assert.ok(encoded.includes("ic10"));
    }
    await open(`${extension}-to-png/`, file);
    const decoded = await fs.readFile(await download());
    assert.equal(decoded.readUInt32BE(16), size);
    assert.equal(decoded.readUInt32BE(20), size);
    await checkOriginal(file, encoded.length);
    await open(`png-to-${extension}/`, { name: "original.png", mimeType: "image/png", buffer: data });
    const raster = await download();
    await open(`${extension}-to-png/`, raster);
    const roundTrip = await fs.readFile(await download());
    assert.equal(roundTrip.readUInt32BE(16), 128);
    assert.equal(roundTrip.readUInt32BE(20), 128);
  }
  assert.deepEqual(errors, []);
}

(async () => {
  const directory = await fs.mkdtemp(path.join(os.tmpdir(), "focale-convert-"));
  const browser = await chromium.launch({ executablePath: process.env.CHROME });
  try {
    await checkLanguages(browser);
    await check(browser, directory);
    console.log("Browser conversions, downloads and network checks passed.");
  } finally {
    await browser.close();
    await fs.rm(directory, { recursive: true, force: true });
  }
})().catch((error) => {
  console.error(error);
  process.exitCode = 1;
});
