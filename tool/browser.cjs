// Helpers shared by the browser tests of the three tools.
const { chromium } = require("playwright");
const assert = require("node:assert/strict");

/** Opens a page that records script errors, failed responses and remote requests. */
async function openPage(browser, origin, options) {
  const page = await browser.newPage({ acceptDownloads: true, ...options });
  const errors = [];
  page.on("pageerror", (error) => errors.push(error.message));
  page.on("request", (request) => {
    const url = new URL(request.url());
    if (
      !["blob:", "data:"].includes(url.protocol) &&
      (url.origin !== new URL(origin).origin || request.method() !== "GET")
    )
      errors.push(request.method() + " " + request.url());
  });
  page.on("response", (response) => {
    if (response.status() >= 400)
      errors.push(response.status() + " " + response.url());
  });
  const button = (name) => page.getByRole("button", { name, exact: true });
  /** Clicks a button name or a locator where Flutter paints it. */
  async function press(target) {
    if (typeof target === "string") target = button(target);
    await target.waitFor();
    await target.scrollIntoViewIfNeeded();
    const box = await target.boundingBox();
    assert.ok(box);
    await page.mouse.click(box.x + box.width / 2, box.y + box.height / 2);
  }
  /** Presses a control and returns the download that it starts. */
  async function download(target) {
    const [file] = await Promise.all([
      page.waitForEvent("download"),
      press(target),
    ]);
    return file;
  }
  return { page, errors, button, press, download };
}

/** Starts Chromium, always closes it and reports a failure to the caller. */
async function run(check) {
  const browser = await chromium.launch({
    executablePath: process.env.CHROME || undefined,
  });
  try {
    await check(browser);
  } finally {
    await browser.close();
  }
}

module.exports = {
  openPage,
  run: (check) =>
    run(check).catch((error) => {
      console.error(error);
      process.exitCode = 1;
    }),
};
