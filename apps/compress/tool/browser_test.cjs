// Exercise a real release with deterministic, locally generated image data.
const { openPage, run } = require("../../../tool/browser.cjs");
const assert = require("node:assert/strict");
const fs = require("node:fs/promises");
const origin = process.env.COMPRESS_ORIGIN || "http://127.0.0.1:8772";

// A little texture makes the effect of lossy encoding measurable.
function landscape() {
  const canvas = document.createElement("canvas");
  const w = (canvas.width = 1200),
    h = (canvas.height = 800);
  const g = canvas.getContext("2d");
  let seed = 193;
  const noise = () => (seed = (seed * 16807) % 2147483647) / 2147483647;
  const sky = g.createLinearGradient(0, 0, 0, 560);
  ["#355b99", "#619cc3", "#f3ada0", "#ffd68a"].forEach((c, i) =>
    sky.addColorStop(i / 3, c),
  );
  g.fillStyle = sky;
  g.fillRect(0, 0, w, h);
  g.fillStyle = "#fff4cb";
  g.beginPath();
  g.arc(753, 274, 91, 0, Math.PI * 2);
  g.fill();
  for (const [layer, color] of [
    "#af7c94",
    "#845e82",
    "#473f65",
    "#233859",
    "#14243e",
  ].entries()) {
    g.fillStyle = color;
    g.beginPath();
    g.moveTo(0, h);
    let offset = 0;
    for (let x = 0; x <= w; x += 2) {
      offset = 0.94 * offset + noise() * 12 - 6;
      const y =
        380 +
        layer * 82 +
        Math.sin(x * 0.006 + layer * 3) * 80 +
        Math.cos(x * 0.015 + layer) * 27 +
        offset;
      g.lineTo(x, y);
      if (layer > 2 && noise() < 0.16) {
        const height = (15 + noise() * 90) * (layer - 2) * 0.75;
        for (let i = 0; i < 5; i++) {
          g.lineTo(
            x - height * 0.12 + i * height * 0.02,
            y - height * i * 0.15,
          );
          g.lineTo(x, y - height * (i * 0.15 + 0.43));
          g.lineTo(
            x + height * 0.12 - i * height * 0.02,
            y - height * i * 0.15,
          );
        }
        g.lineTo(x, y);
      }
    }
    g.lineTo(w, h);
    g.closePath();
    g.fill();
  }
  const image = g.getImageData(0, 0, w, h);
  for (let i = 0; i < image.data.length; i += 4) {
    const grain = (noise() - 0.5) * 18;
    for (let c = 0; c < 3; c++) image.data[i + c] += grain;
  }
  g.putImageData(image, 0, 0);
  return canvas.toDataURL("image/jpeg", 0.98).split(",")[1];
}

async function check(browser) {
  const { page, errors, button, press, download } = await openPage(browser, origin, {
    locale: "fr",
    viewport: { width: 1366, height: 1010 },
  });
  page.setDefaultTimeout(15000);
  async function select(value, label = "Format de sortie") {
    const field = page.getByRole("textbox", { name: label, exact: true });
    await press(field);
    const choice = page.getByRole("radio", { name: value, exact: true });
    if (value === "Compression sans perte") {
      // Flutter exposes offscreen choices in the scrollable palette popup.
      const current = await page
        .getByRole("radio", { checked: true })
        .boundingBox();
      await page.mouse.move(
        current.x + current.width / 2,
        current.y + current.height / 2,
      );
      await page.mouse.wheel(0, -400);
      const bounds = await field.boundingBox();
      await page.waitForFunction(
        ({ option, bottom }) => {
          const rect = option.getBoundingClientRect();
          return rect.top + rect.height / 2 > bottom;
        },
        { option: await choice.elementHandle(), bottom: bounds.y + bounds.height },
      );
    }
    await press(choice);
    await choice.waitFor({ state: "hidden" });
    await button("Télécharger").waitFor();
  }
  async function save(label, name) {
    const file = await download(label);
    assert.equal(file.suggestedFilename(), name);
    return fs.readFile(await file.path());
  }
  async function dimensions(data) {
    return page.evaluate(async (base64) => {
      const bytes = Uint8Array.from(atob(base64), (c) => c.charCodeAt(0));
      const bitmap = await createImageBitmap(new Blob([bytes]));
      const size = [bitmap.width, bitmap.height];
      bitmap.close();
      return size;
    }, data.toString("base64"));
  }
  async function screenshot(name) {
    if (process.env.COMPRESS_OUTPUT) {
      await page.evaluate(() => document.fonts.ready);
      await page.screenshot({
        path: process.env.COMPRESS_OUTPUT + "/" + name + ".png",
        fullPage: true,
      });
    }
  }
  try {
    await page.goto(origin + "/");
    await page.waitForURL(origin + "/fr/");
    const title = await page.title();
    await screenshot("home");
    const buffer = Buffer.from(await page.evaluate(landscape), "base64");
    const file = { name: "Alpes.jpg", mimeType: "image/jpeg", buffer };
    await page.setInputFiles("#input", file);
    await page
      .locator("flt-semantics-placeholder")
      .evaluate((el) => el.click());
    await button("Télécharger").waitFor();
    assert.equal(await page.title(), title);
    const jpeg = await save("Télécharger", "Alpes.jpg");
    assert.ok(
      jpeg.length < buffer.length && jpeg[0] === 255 && jpeg[1] === 216,
    );
    assert.deepEqual(await dimensions(jpeg), [1200, 800]);
    await screenshot("desktop");
    const slider = page.getByRole("slider", { name: /Comparer/ });
    const initial = await slider.boundingBox();
    const x = initial.x + initial.width / 2,
      y = initial.y + initial.height / 2;
    await page.mouse.move(x, y);
    await page.mouse.down();
    await page.mouse.move(x + 98, y, { steps: 10 });
    await page.mouse.up();
    await page.waitForFunction(
      (left) =>
        document
          .querySelector('[aria-label*="Comparer"]')
          .getBoundingClientRect().left >
        left + 35,
      initial.x,
    );

    await press("+");
    await press("Ajuster");
    await press(page.getByRole("checkbox", { name: "Poids cible" }));
    const input = page.getByRole("textbox").last();
    await press(input);
    await page.waitForFunction(() =>
      ["INPUT", "TEXTAREA"].includes(document.activeElement?.tagName),
    );
    await page.keyboard.press("Control+a");
    await page.keyboard.insertText("8");
    await page.getByText(/Poids cible dépassé/).waitFor();
    await press(
      page.getByRole("checkbox", {
        name: "Autoriser la réduction des dimensions",
      }),
    );
    await button("Télécharger").waitFor();
    const smaller = await save("Télécharger", "Alpes.jpg");
    assert.ok(smaller.length <= 8 * 1024);
    const [width, height] = await dimensions(smaller);
    assert.ok(
      width < 1200 && height < 800 && Math.abs(width - height * 1.5) <= 1,
    );
    await screenshot("target");
    await press(page.getByRole("checkbox", { name: "Poids cible" }));
    let avif;
    for (const format of ["WebP", "AVIF", "PNG"]) {
      await select(format);
      const data = await save("Télécharger", "Alpes." + format.toLowerCase());
      if (format === "WebP")
        assert.equal(data.toString("ascii", 8, 12), "WEBP");
      if (format === "AVIF") {
        assert.equal(data.toString("ascii", 4, 8), "ftyp");
        avif = data;
      }
      if (format === "PNG") {
        assert.equal(data.toString("ascii", 1, 4), "PNG");
        assert.notEqual(data[25], 3);
        await select("16 couleurs", "Palette PNG");
        const indexed = await save("Télécharger", "Alpes.png");
        assert.equal(indexed[25], 3);
        assert.equal(indexed[24], 4);
        assert.equal(indexed.toString("ascii", 37, 41), "PLTE");
        assert.equal(indexed.readUInt32BE(33), 16 * 3);
        assert.ok(indexed.length < data.length);
        assert.deepEqual(await dimensions(indexed), [1200, 800]);
        await page.locator("flutter-view [role=img]").nth(1).waitFor();
        await screenshot("palette");
        await select("Compression sans perte", "Palette PNG");
        const restored = await save("Télécharger", "Alpes.png");
        assert.equal(restored[25], data[25]);
        assert.ok(restored.equals(data));
      }
      await page.locator("flutter-view [role=img]").nth(1).waitFor();
      assert.deepEqual(await dimensions(data), [1200, 800]);
      await screenshot(format);
      assert.doesNotMatch(
        await page.locator("flutter-view").ariaSnapshot(),
        /Aperçu indisponible/,
      );
    }
    await press("Tout effacer");
    await page.locator("#empty").waitFor();
    // AVIF has a separate preview path for both sides of the divider.
    await page.setInputFiles("#input", {
      name: "Alpes.avif",
      mimeType: "image/avif",
      buffer: avif,
    });
    await button("Télécharger").waitFor();
    await page.locator("flutter-view [role=img]").nth(1).waitFor();
    const roundTrip = await save("Télécharger", "Alpes.avif");
    assert.ok(roundTrip.length <= avif.length);
    assert.deepEqual(await dimensions(roundTrip), [1200, 800]);
    await press("Tout effacer");
    await page.locator("#empty").waitFor();
    await page.setViewportSize({ width: 390, height: 844 });
    await page.setInputFiles("#input", [file, file]);
    await button("Télécharger le ZIP").waitFor();
    await press("Image suivante");
    const zip = await save("Télécharger le ZIP", "Focale Compress.zip");
    assert.ok(
      zip.subarray(0, 2).toString() === "PK" &&
        zip.includes("Alpes.jpg") &&
        zip.includes("Alpes (2).jpg"),
    );
    await screenshot("mobile");
    await press("Tout effacer");
    await page.locator("#empty").waitFor();
    await page.setInputFiles("#input", {
      ...file,
      buffer: Buffer.from("invalid"),
    });
    await page.getByText(/image trop grande/).waitFor();
    assert.equal(await button("Télécharger").isDisabled(), true);
    assert.deepEqual(errors, []);
    console.log(
      "Verified local compression, target size, four formats, indexed PNG, downloads, ZIP and invalid input.",
    );
  } catch (error) {
    console.error(errors, await page.locator("body").ariaSnapshot());
    await screenshot("failure");
    throw error;
  } finally {
    await page.close();
  }
}

run(check);
