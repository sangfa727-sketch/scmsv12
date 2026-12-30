const { test, expect } = require('@playwright/test');

test('SCMS homepage serves successfully in CI', async ({ page }) => {
  const response = await page.goto('/', { waitUntil: 'domcontentloaded' });

  expect(response, 'homepage should return an HTTP response').not.toBeNull();
  expect(response.status(), 'homepage should not return an HTTP error').toBeLessThan(400);
  await expect(page.locator('body')).not.toBeEmpty();
});

test('SCMS core module page shells are present in the app document', async ({ page }) => {
  await page.goto('/', { waitUntil: 'domcontentloaded' });

  const corePages = [
    '#page-dashboard',
    '#page-students',
    '#page-attend',
    '#page-daily',
    '#page-hw',
    '#page-grades',
    '#page-billing',
    '#page-admissions',
    '#page-library',
    '#page-transport',
    '#page-parents',
    '#page-timetable',
    '#page-chat',
  ];

  for (const selector of corePages) {
    await expect(page.locator(selector), `core page shell ${selector} should exist`).toHaveCount(1);
  }
});

test('web session logout in one tab clears another tab and reloads it', async ({ page }) => {
  const context = page.context();
  const otherTab = await context.newPage();
  const verifyUrl = /\\/rest\\/v1\\/rpc\\/rpc_web_session_verify/;
  await context.route(verifyUrl, async (route) => {
    await route.fulfill({
      status: 200,
      contentType: 'application/json',
      body: JSON.stringify({
        ok: true,
        teacher_name: 'CI Teacher',
        role: 'teacher',
        school_id: 'CI-SCHOOL',
        must_change_password: false,
      }),
    });
  });

  await page.goto('/', { waitUntil: 'domcontentloaded' });
  await page.evaluate(() => {
    localStorage.setItem('scms_web_session', JSON.stringify({
      type: 'web',
      session_token: 'ci-cross-tab-session',
      school_id: 'CI-SCHOOL',
      teacher_id: 'CI-TEACHER',
      role: 'teacher',
    }));
  });

  // Open the second tab after the shared session exists. This isolates the
  // logout propagation case from the separate account-switch/reload case.
  await otherTab.goto('/', { waitUntil: 'domcontentloaded' });
  await expect.poll(async () => otherTab.evaluate(() => {
    try { return JSON.parse(localStorage.getItem('scms_web_session') || 'null')?.session_token || null; }
    catch { return null; }
  }), { timeout: 10000 }).toBe('ci-cross-tab-session');

  let otherTabReloads = 0;
  otherTab.on('framenavigated', (frame) => {
    if (frame === otherTab.mainFrame()) otherTabReloads += 1;
  });

  await page.evaluate(() => localStorage.removeItem('scms_web_session'));
  await expect.poll(() => otherTabReloads, { timeout: 10000 }).toBeGreaterThan(0);
  await expect.poll(async () => otherTab.evaluate(() => {
    try { return JSON.parse(localStorage.getItem('scms_web_session') || 'null')?.session_token || null; }
    catch { return null; }
  }), { timeout: 10000 }).toBeNull();
  await expect.poll(async () => otherTab.evaluate(() => {
    try { return JSON.parse(sessionStorage.getItem('scms_web_session') || 'null')?.session_token || null; }
    catch { return null; }
  }), { timeout: 10000 }).toBeNull();

  await otherTab.close();
});
