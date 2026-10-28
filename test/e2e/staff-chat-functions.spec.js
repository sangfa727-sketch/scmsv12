const { test, expect } = require('@playwright/test');

async function installMockWebSession(page) {
  // Seed a non-production test session before app scripts run. The matching RPC
  // routes are local Playwright fixtures only; no production auth code is bypassed.
  await page.addInitScript(() => {
    localStorage.setItem('scms_web_session', JSON.stringify({
      type: 'web',
      session_token: 'e2e-test-session-token-1234567890',
      teacher_id: 'teacher-1',
      teacher_name: 'Test Teacher',
      school_id: 'school-1',
      role: 'teacher'
    }));
  });
  // Keep the UI suite isolated from live Supabase and avoid waiting on network
  // timeouts for unrelated bootstrap refresh calls.
  await page.route('**/rest/v1/rpc/**', route => route.fulfill({
    status: 200,
    contentType: 'application/json',
    body: JSON.stringify({ ok: true, data: [], students: [], rows: [] })
  }));
  await page.route('**/rest/v1/rpc/rpc_web_session_verify', route => route.fulfill({
    status: 200,
    contentType: 'application/json',
    body: JSON.stringify({
      ok: true,
      teacher_name: 'Test Teacher',
      role: 'teacher',
      school_id: 'school-1',
      must_change_password: false
    })
  }));
  await page.route('**/rest/v1/rpc/rpc_web_bootstrap', route => route.fulfill({
    status: 200,
    contentType: 'application/json',
    body: JSON.stringify({
      ok: true,
      school_id: 'school-1',
      school_name: 'Test School',
      teacher_id: 'teacher-1',
      teacher_name: 'Test Teacher',
      teacher_role: 'teacher',
      is_admin: false,
      school_config: {},
      classes: [],
      assigned_classes: [],
      assigned_subjects: [],
      permissions: []
    })
  }));
}

async function mountSmartChat(page, render = true) {
  // Keep the mocked web-session fixture installed before navigation. Clearing
  // browser storage here would make session-dependent UI calls fail closed.
  await installMockWebSession(page);
  await page.goto('/', { waitUntil: 'domcontentloaded' });
  await page.waitForFunction(() =>
    typeof window.renderChat === 'function' &&
    typeof window.switchChatChannel === 'function' &&
    typeof window.switchChatMode === 'function' &&
    !!window.APP
  );

  await page.evaluate((shouldRender) => {
    window.APP.platform = 'native';
    window.APP.currentPage = 'chat';
    window.APP.teacher_id = 'teacher-1';
    window.APP.teacher_name = 'Test Teacher';
    window.APP.school_id = 'school-1';
    window.APP.is_admin = false;
    document.querySelectorAll('.page').forEach(el => el.classList.remove('active'));
    document.getElementById('page-chat')?.classList.add('active');
    window.__chatTestCalls = [];

    const record = (name, ...args) => {
      window.__chatTestCalls.push({ name, args });
    };
    const now = '2026-10-10T08:00:00.000Z';
    // Keep the original API object identity: chat modules may retain references
    // to it. Replacing window.API leaves those references calling real session APIs.
    const testApi = window.API;
    Object.keys(testApi).forEach(key => delete testApi[key]);
    Object.assign(testApi, {
      getChatMessages: async (...args) => {
        record('getChatMessages', ...args);
        return [{ id: 'msg-1', teacher_id: 'teacher-2', teacher_name: 'Other Teacher', text: 'Staff hello', created_at: now }];
      },
      sendChatMessage: async (...args) => {
        record('sendChatMessage', ...args);
        return { ok: true, message: { id: 'msg-2', teacher_id: 'teacher-1', teacher_name: 'Test Teacher', text: args[1], created_at: now } };
      },
      getDirectStaffDirectory: async (...args) => {
        record('getDirectStaffDirectory', ...args);
        return [{ teacher_id: 'teacher-2', teacher_name: 'Other Teacher', role: 'Teacher', status: 'active' }];
      },
      getDirectConversations: async (...args) => {
        record('getDirectConversations', ...args);
        return [{ conversation_id: 21, teacher_id: 'teacher-2', teacher_name: 'Other Teacher', role: 'Teacher', last_message: 'Private hello', unread_count: 1 }];
      },
      openDirectConversation: async (...args) => {
        record('openDirectConversation', ...args);
        return { ok: true, conversation_id: 21, peer: { teacher_id: 'teacher-2', teacher_name: 'Other Teacher', role: 'Teacher' } };
      },
      getDirectMessages: async (...args) => {
        record('getDirectMessages', ...args);
        return [{ id: 'dm-1', teacher_id: 'teacher-2', teacher_name: 'Other Teacher', text: 'Private hello', created_at: now }];
      },
      sendDirectMessage: async (...args) => {
        record('sendDirectMessage', ...args);
        return { ok: true };
      },
      markDirectRead: async (...args) => {
        record('markDirectRead', ...args);
        return { ok: true };
      },
      getStaffAnnouncements: async (...args) => {
        record('getStaffAnnouncements', ...args);
        return [{ id: '11111111-1111-4111-8111-111111111111', message_type: 'notice', reason: 'School update', body: 'Read this announcement', created_at: now }];
      },
      markStaffAnnouncementRead: async (...args) => {
        record('markStaffAnnouncementRead', ...args);
        return { ok: true };
      },
      getInquiryTickets: async (...args) => {
        record('getInquiryTickets', ...args);
        return [{ id: 41, subject: 'Parent request', status: 'OPEN', priority: 'NORMAL', created_at: now, unread_count: 0 }];
      },
      createInquiryTicket: async (...args) => {
        record('createInquiryTicket', ...args);
        return { ok: true, ticket: { id: 42 } };
      },
      openInquiryTicket: async (...args) => {
        record('openInquiryTicket', ...args);
        return { ok: true, ticket: { id: 41, subject: 'Parent request', status: 'OPEN', priority: 'NORMAL' }, messages: [] };
      },
      sendInquiryMessage: async (...args) => {
        record('sendInquiryMessage', ...args);
        return { ok: true };
      },
      markInquiryRead: async (...args) => {
        record('markInquiryRead', ...args);
        return { ok: true };
      },
      updateInquiryTicket: async (...args) => {
        record('updateInquiryTicket', ...args);
        return { ok: true };
      },
      getChatGroups: async (...args) => {
        record('getChatGroups', ...args);
        return [{ id: 31, name: 'Planning Group', group_type: 'PROJECT', status: 'ACTIVE', unread_count: 0 }];
      },
      createChatGroup: async (...args) => {
        record('createChatGroup', ...args);
        return { ok: true, group_id: 32 };
      },
      openChatGroup: async (...args) => {
        record('openChatGroup', ...args);
        return { ok: true, group: { id: 31, name: 'Planning Group', group_type: 'PROJECT', status: 'ACTIVE' }, messages: [] };
      },
      sendChatGroupMessage: async (...args) => {
        record('sendChatGroupMessage', ...args);
        return { ok: true };
      },
      markChatGroupRead: async (...args) => {
        record('markChatGroupRead', ...args);
        return { ok: true };
      },
      getGradeChats: async (...args) => {
        record('getGradeChats', ...args);
        return [{ grade_name: 'Grade 1', unread_count: 0 }];
      },
      openGradeChat: async (...args) => {
        record('openGradeChat', ...args);
        return { ok: true, grade_name: 'Grade 1', rows: [] };
      },
      sendGradeMessage: async (...args) => {
        record('sendGradeMessage', ...args);
        return { ok: true };
      },
      markGradeRead: async (...args) => {
        record('markGradeRead', ...args);
        return { ok: true };
      },
      getDepartmentChats: async (...args) => {
        record('getDepartmentChats', ...args);
        return [{ id: 51, department_code: 'SCI', department_name: 'Science Department', is_active: true }];
      },
      adminUpsertDepartment: async (...args) => {
        record('adminUpsertDepartment', ...args);
        return { ok: true, department_id: 52 };
      },
      adminSetDepartmentMembers: async (...args) => {
        record('adminSetDepartmentMembers', ...args);
        return { ok: true, member_count: (args[1] || []).length };
      },
      openDepartmentChat: async (...args) => {
        record('openDepartmentChat', ...args);
        return { ok: true, department: { id: 51, department_code: 'SCI', department_name: 'Science Department' }, messages: [] };
      },
      sendDepartmentMessage: async (...args) => {
        record('sendDepartmentMessage', ...args);
        return { ok: true };
      },
      getChatGradeTargets: async (...args) => {
        record('getChatGradeTargets', ...args);
        return ['Grade 1'];
      },
      getChatRecipientPreview: async (...args) => {
        record('getChatRecipientPreview', ...args);
        return [{ teacher_id: 'teacher-2', teacher_name: 'Other Teacher', role: 'Teacher' }];
      },
      createStaffAnnouncement: async (...args) => {
        record('createStaffAnnouncement', ...args);
        return { ok: true, recipient_count: 1 };
      }
    });
    window.API = testApi;

    if (shouldRender) window.renderChat();
  }, render);
}


test('Desktop Chat entry does not change the existing SCMS chrome visibility', async ({ page }) => {
  await page.setViewportSize({ width: 1280, height: 900 });
  await mountSmartChat(page, false);
  const selectors = ['#appHeader', '#sidebar', '#sidebarBackdrop', '#tabBar', '#fab'];
  const before = await page.evaluate((items) => Object.fromEntries(items.map((selector) => {
    const element = document.querySelector(selector);
    return [selector, element ? getComputedStyle(element).display : 'missing'];
  })), selectors);

  await page.evaluate(() => window.renderChat());

  const after = await page.evaluate((items) => Object.fromEntries(items.map((selector) => {
    const element = document.querySelector(selector);
    return [selector, element ? getComputedStyle(element).display : 'missing'];
  })), selectors);
  expect(after).toEqual(before);
  await expect(page.locator('#appHeader')).toBeVisible();
  await expect(page.locator('.smart-chat-hero')).toBeVisible();
  await expect(page.locator('.smart-chat-mode-switch')).toBeVisible();
  await expect(page.locator('.sc-chat-topbar')).toBeHidden();
});

test('Mobile Chat entry hides the global chrome and uses the mobile topbar', async ({ page }) => {
  await page.setViewportSize({ width: 390, height: 844 });
  await mountSmartChat(page, false);
  await page.evaluate(() => window.renderChat());

  for (const selector of ['#appHeader', '#sidebar', '#sidebarBackdrop', '#tabBar', '#fab']) {
    const element = page.locator(selector);
    if (await element.count()) {
      await expect(element).toBeHidden();
    }
  }
  await expect(page.locator('.sc-chat-topbar')).toBeVisible();
});

async function calls(page, name) {
  return page.evaluate((target) => window.__chatTestCalls.filter(x => x.name === target), name);
}

test('Smart Chat loads All Staff messages through the API', async ({ page }) => {
  await mountSmartChat(page);
  await expect(page.locator('#chatStream')).toContainText('Staff hello');
  expect(await calls(page, 'getChatMessages')).toHaveLength(1);
});

test('All Staff composer sends a message and restores its controls', async ({ page }) => {
  await mountSmartChat(page);
  await page.locator('#chatInput').fill('Functional test message');
  await page.locator('#chatSendBtn').click();
  await expect.poll(async () => (await calls(page, 'sendChatMessage')).length).toBe(1);
  expect((await calls(page, 'sendChatMessage'))[0].args).toEqual(['staff', 'Functional test message']);
  await expect(page.locator('#chatInput')).toBeEnabled();
  await expect(page.locator('#chatStream')).toContainText('Functional test message');
});

test('Direct Chat loads the staff directory and opens a private conversation', async ({ page }) => {
  await mountSmartChat(page);
  await page.evaluate(() => window.switchChatChannel('direct'));
  await expect.poll(async () => (await calls(page, 'getDirectStaffDirectory')).length).toBeGreaterThan(0);
  await expect(page.locator('#directConversationList')).toContainText('Other Teacher');
  await page.evaluate(() => window.openDirectChat('teacher-2'));
  await expect.poll(async () => (await calls(page, 'getDirectMessages')).length).toBeGreaterThan(0);
  await expect(page.locator('#directMessageStream')).toContainText('Private hello');
});

test('Official Announcements loads and marks the selected UUID announcement read', async ({ page }) => {
  await mountSmartChat(page);
  await page.evaluate(() => window.switchChatChannel('announcements'));
  await expect.poll(async () => (await calls(page, 'getStaffAnnouncements')).length).toBeGreaterThan(0);
  await expect(page.locator('#announcementList')).toContainText('Read this announcement');
  await page.evaluate(() => window._openAnnouncement('11111111-1111-4111-8111-111111111111'));
  await expect(page.locator('#announcementStream')).toContainText('Read this announcement');
  await expect.poll(async () => (await calls(page, 'markStaffAnnouncementRead')).length).toBeGreaterThan(0);
});

test('Inquiry workspace loads its ticket list', async ({ page }) => {
  await mountSmartChat(page);
  await page.evaluate(() => window.switchChatChannel('tickets'));
  await expect.poll(async () => (await calls(page, 'getInquiryTickets')).length).toBeGreaterThan(0);
  await expect(page.locator('#inquiryTicketList')).toContainText('Parent request');
});

test('Project and event workspace loads the group list', async ({ page }) => {
  await mountSmartChat(page);
  await page.evaluate(() => window.switchChatChannel('events'));
  await expect.poll(async () => (await calls(page, 'getChatGroups')).length).toBeGreaterThan(0);
  await expect(page.locator('#chatGroupList')).toContainText('Planning Group');
});

test('Department workspace requests department channels', async ({ page }) => {
  await mountSmartChat(page);
  await page.evaluate(() => window.switchChatChannel('departments'));
  await expect.poll(async () => (await calls(page, 'getDepartmentChats')).length).toBeGreaterThan(0);
  await expect(page.locator('#smartChatModeBody')).toContainText('Science Department');
});

test('Department conversation sends a message through the API', async ({ page }) => {
  await mountSmartChat(page);
  await page.evaluate(() => window.switchChatChannel('departments'));
  await page.locator('[data-testid="department-row-51"]').click();
  const input = page.locator('#departmentChatInput');
  await expect(input).toBeEnabled();
  await input.fill('Department send functional check');
  await page.locator('#departmentSendBtn').click();
  await expect.poll(async () => (await calls(page, 'sendDepartmentMessage')).length).toBe(1);
  expect((await calls(page, 'sendDepartmentMessage'))[0].args).toEqual([51, 'Department send functional check']);
  await expect(input).toBeEnabled();
});

test('Project and event group conversation sends a message through the API', async ({ page }) => {
  await mountSmartChat(page);
  await page.evaluate(() => window.switchChatChannel('events'));
  await page.locator('#chatGroupList button').filter({ hasText: 'Planning Group' }).click();
  const input = page.locator('#chatGroupInput');
  await expect(input).toBeVisible();
  await input.fill('Group send functional check');
  await page.locator('form').filter({ has: input }).locator('button[type="submit"]').click();
  await expect.poll(async () => (await calls(page, 'sendChatGroupMessage')).length).toBe(1);
  expect((await calls(page, 'sendChatGroupMessage'))[0].args).toEqual([31, 'Group send functional check']);
});

test('Grade conversation sends a message through the API', async ({ page }) => {
  await mountSmartChat(page);
  await page.evaluate(() => {
    window.switchChatChannel('departments');
    window._showGradeWorkspace();
  });
  await expect(page.locator('#gradeList')).toContainText('Grade 1');
  await page.locator('[data-testid="grade-row-Grade 1"]').click();
  const input = page.locator('#gradeChatInput');
  await expect(input).toBeVisible();
  await input.fill('Grade send functional check');
  await page.locator('form').filter({ has: input }).locator('button[type="submit"]').click();
  await expect.poll(async () => (await calls(page, 'sendGradeMessage')).length).toBe(1);
  expect((await calls(page, 'sendGradeMessage'))[0].args).toEqual(['Grade 1', 'Grade send functional check']);
});

test('Department Chat preserves the draft and restores controls when sending fails', async ({ page }) => {
  await mountSmartChat(page);
  await page.evaluate(() => window.switchChatChannel('departments'));
  await page.locator('[data-testid="department-row-51"]').click();
  await page.evaluate(() => {
    window.API.sendDepartmentMessage = async (...args) => {
      window.__chatTestCalls.push({ name: 'sendDepartmentMessage', args });
      return { ok: false, error: 'simulated send rejection' };
    };
  });
  const input = page.locator('#departmentChatInput');
  await input.fill('Keep this department draft');
  await page.locator('#departmentSendBtn').click();
  await expect.poll(async () => (await calls(page, 'sendDepartmentMessage')).length).toBe(1);
  await expect(input).toHaveValue('Keep this department draft');
  await expect(input).toBeEnabled();
  await expect(page.locator('#departmentSendBtn')).toBeEnabled();
});

test('Project and event group Chat preserves the draft when sending fails', async ({ page }) => {
  await mountSmartChat(page);
  await page.evaluate(() => window.switchChatChannel('events'));
  await page.locator('#chatGroupList button').filter({ hasText: 'Planning Group' }).click();
  await page.evaluate(() => {
    window.API.sendChatGroupMessage = async (...args) => {
      window.__chatTestCalls.push({ name: 'sendChatGroupMessage', args });
      return { ok: false, error: 'simulated send rejection' };
    };
  });
  const input = page.locator('#chatGroupInput');
  await input.fill('Keep this group draft');
  await page.locator('form').filter({ has: input }).locator('button[type="submit"]').click();
  await expect.poll(async () => (await calls(page, 'sendChatGroupMessage')).length).toBe(1);
  await expect(input).toHaveValue('Keep this group draft');
  await expect(input).toBeVisible();
});

test('Grade Chat preserves the draft when sending fails', async ({ page }) => {
  await mountSmartChat(page);
  await page.evaluate(() => {
    window.switchChatChannel('departments');
    window._showGradeWorkspace();
  });
  await page.locator('[data-testid="grade-row-Grade 1"]').click();
  await page.evaluate(() => {
    window.API.sendGradeMessage = async (...args) => {
      window.__chatTestCalls.push({ name: 'sendGradeMessage', args });
      return { ok: false, error: 'simulated send rejection' };
    };
  });
  const input = page.locator('#gradeChatInput');
  await input.fill('Keep this grade draft');
  await page.locator('form').filter({ has: input }).locator('button[type="submit"]').click();
  await expect.poll(async () => (await calls(page, 'sendGradeMessage')).length).toBe(1);
  await expect(input).toHaveValue('Keep this grade draft');
  await expect(input).toBeVisible();
});

test('AI Assistant remains clearly labelled as a preview, not a connected chat', async ({ page }) => {
  await mountSmartChat(page);
  await page.evaluate(() => window.switchChatMode('ai'));
  await expect(page.locator('.smart-chat-ai-card')).toContainText(/not connected|UI shell only|connection is being prepared/i);
  await expect(page.locator('#aiChatInput')).toBeVisible();
});

test('AI Assistant confirms a guarded write and reuses the server-issued confirmation', async ({ page }) => {
  await mountSmartChat(page);
  const requests = [];
  await page.route('https://startlight.app.n8n.cloud/webhook/scms/v12/ai', async route => {
    const request = route.request();
    const origin = request.headers().origin || '*';
    const corsHeaders = {
      'access-control-allow-origin': origin,
      'access-control-allow-methods': 'POST, OPTIONS',
      'access-control-allow-headers': 'content-type'
    };
    if (request.method() === 'OPTIONS') {
      await route.fulfill({ status: 204, headers: corsHeaders, body: '' });
      return;
    }
    requests.push(request.postDataJSON());
    if (requests.length === 1) {
      await route.fulfill({
        status: 200,
        headers: corsHeaders,
        contentType: 'application/json',
        body: JSON.stringify({ response: {
          ok: true,
          ready: true,
          confirmation_required: true,
          confirmation_id: 'cfm-e2e-test',
          action_digest: 'digest-e2e-test',
          action: 'update_student',
          summary: 'Update student record',
          risk: 'medium'
        } })
      });
      return;
    }
    await route.fulfill({
      status: 200,
      headers: corsHeaders,
      contentType: 'application/json',
      body: JSON.stringify({ response: { ok: true, action: 'update_student', message: 'SCMS action completed.' } })
    });
  });
  await page.evaluate(() => {
    window.SCMS_CONFIG.N8N_AI_WEBHOOK = 'https://startlight.app.n8n.cloud/webhook/scms/v12/ai';
    window.SCMS_CONFIG.BACKEND_ENABLED = true;
    window.switchChatMode('ai');
  });
  await page.locator('#aiChatInput').fill('Update Alice name');
  await page.locator('#aiChatInput').press('Enter');
  await expect(page.getByRole('button', { name: 'Confirm and execute' })).toBeVisible();
  await page.getByRole('button', { name: 'Confirm and execute' }).click();
  await expect.poll(() => requests.length).toBe(2);
  expect(requests[0]).toMatchObject({ message: 'Update Alice name', channel: 'staff', confirmed: false });
  expect(requests[1]).toMatchObject({
    message: 'Update Alice name',
    channel: 'staff',
    confirmed: true,
    confirmation_id: 'cfm-e2e-test',
    action_digest: 'digest-e2e-test'
  });
  await expect(page.locator('#aiChatResults')).toContainText('SCMS action completed.');
});

test('mobile full-screen chat uses one topbar and persists chat type selection', async ({ page }) => {
  await page.setViewportSize({ width: 390, height: 844 });
  await mountSmartChat(page);
  await expect(page.locator('.sc-chat-topbar')).toBeVisible();
  await expect(page.locator('#chatComposer')).toBeVisible();
  await expect.poll(() => page.locator('#chatComposer').evaluate(el => getComputedStyle(el).position)).toBe('sticky');
  await expect(page.locator('.smart-chat-hero')).toBeHidden();
  await expect(page.locator('.smart-chat-mode-switch')).toBeHidden();
  await expect(page.locator('.sc-chat-mode-pill')).toContainText(/School Chat/i);
  await page.locator('.sc-chat-mode-pill').click();
  await expect(page.locator('#scChatTypeMenu')).toBeHidden();
  await expect(page.locator('.sc-chat-mode-pill')).toContainText(/AI Assistant|AI Chat/i);
  await expect.poll(() => page.evaluate(() => localStorage.getItem('scms_chat_mode'))).toBe('ai');
  await page.locator('.sc-chat-topbar .sc-chat-top-action').nth(1).click();
  await expect(page.locator('#scChatTypeMenu')).toBeVisible();
  await expect(page.locator('#scChatTypeMenu [role="menuitemradio"]')).toHaveCount(0);
  await page.locator('.sc-chat-topbar .sc-chat-top-action').first().click();
  await expect(page.locator('html')).not.toHaveClass(/scms-chat-workspace/);
  await expect(page.locator('#page-chat')).toBeVisible();
  await expect(page.locator('#appHeader')).toBeVisible();
  await expect(page.locator('#sidebar')).toBeVisible();
});

test('mobile three-dot chat menu dismisses on outside tap and Escape with compact dimensions', async ({ page }) => {
  await page.setViewportSize({ width: 390, height: 844 });
  await mountSmartChat(page);
  const trigger = page.locator('.sc-chat-topbar .sc-chat-top-action[aria-haspopup="menu"]');
  const menu = page.locator('#scChatTypeMenu');

  await trigger.click();
  await expect(menu).toBeVisible();
  const dimensions = await menu.evaluate(el => {
    const rect = el.getBoundingClientRect();
    return { width: rect.width, height: rect.height, maxHeight: getComputedStyle(el).maxHeight };
  });
  expect(dimensions.width).toBeLessThanOrEqual(230);
  expect(dimensions.height).toBeLessThanOrEqual(320);

  await page.locator('.sc-chat-mode-pill').click();
  await expect(menu).toBeHidden();
  await expect(trigger).toHaveAttribute('aria-expanded', 'false');

  await trigger.click();
  await expect(menu).toBeVisible();
  await page.keyboard.press('Escape');
  await expect(menu).toBeHidden();
  await expect(trigger).toHaveAttribute('aria-expanded', 'false');
});

test('desktop Chat keeps the original hero and mode tabs without mobile topbar', async ({ page }) => {
  await page.setViewportSize({ width: 1280, height: 800 });
  await mountSmartChat(page);
  await expect(page.locator('.sc-chat-topbar')).toBeHidden();
  await expect(page.locator('.smart-chat-hero')).toBeVisible();
  await expect(page.locator('.smart-chat-mode-switch')).toBeVisible();
});


test('Direct Chat composer sends through the API and refreshes the conversation', async ({ page }) => {
  await mountSmartChat(page);
  await page.evaluate(() => window.switchChatChannel('direct'));
  await page.evaluate(() => window.openDirectChat('teacher-2'));
  const input = page.locator('#directChatInput');
  await expect(input).toBeEnabled();
  await input.fill('Direct send functional check');
  await page.locator('#directChatSendBtn').click();
  await expect.poll(async () => (await calls(page, 'sendDirectMessage')).length).toBe(1);
  expect((await calls(page, 'sendDirectMessage'))[0].args).toEqual([21, 'Direct send functional check']);
  await expect(input).toBeEnabled();
});

test('Inquiry ticket composer sends a message through the API', async ({ page }) => {
  await mountSmartChat(page);
  await page.evaluate(() => window.switchChatChannel('tickets'));
  await page.evaluate(() => window._openInquiryTicket(41));
  const input = page.locator('#inquiryChatInput');
  await expect(input).toBeEnabled();
  await input.fill('Inquiry send functional check');
  await page.locator('#inquirySendBtn').click();
  await expect.poll(async () => (await calls(page, 'sendInquiryMessage')).length).toBe(1);
  expect((await calls(page, 'sendInquiryMessage'))[0].args).toEqual([41, 'Inquiry send functional check']);
  await expect(input).toBeEnabled();
});


test('Inquiry workspace creates a ticket and refreshes the list', async ({ page }) => {
  await mountSmartChat(page);
  await page.evaluate(() => window.switchChatChannel('tickets'));
  await page.getByRole('button', { name: /new ticket/i }).click();
  await expect(page.locator('#inquiryDraftOverlay')).toBeVisible();
  await expect(page.locator('#inquiryTicketList')).toContainText('Parent request');
  await page.locator('#inquiryDraftSubject').fill('Functional test ticket');
  await page.locator('#inquiryDraftBody').fill('Ticket creation should call the API and refresh the list.');
  await page.locator('#inquiryDraftPriority').selectOption('NORMAL');
  await page.locator('#inquiryDraftSubmitBtn').click();
  await expect.poll(async () => (await calls(page, 'createInquiryTicket')).length).toBe(1);
  expect((await calls(page, 'createInquiryTicket'))[0].args).toEqual([
    'Functional test ticket',
    'Ticket creation should call the API and refresh the list.',
    null,
    'NORMAL'
  ]);
  await expect(page.locator('#inquiryTicketList')).toContainText('Parent request');
});

test('Direct Chat composer recovers when the send API rejects the message', async ({ page }) => {
  await mountSmartChat(page);
  await page.evaluate(() => {
    window.API.sendDirectMessage = async () => ({ ok: false, error: 'test_rejected' });
    window.switchChatChannel('direct');
  });
  await page.evaluate(() => window.openDirectChat('teacher-2'));
  const input = page.locator('#directChatInput');
  await expect(input).toBeEnabled();
  await input.fill('Rejected direct message');
  await page.locator('#directChatSendBtn').click();
  await expect(input).toHaveValue('Rejected direct message');
  await expect(input).toBeEnabled();
  await expect(page.locator('#directChatSendBtn')).toBeEnabled();
});

test('admin official announcement uses verified recipients and sends through the API', async ({ page }) => {
  await mountSmartChat(page, false);
  await page.evaluate(() => {
    window.APP.is_admin = true;
    window.renderChat();
  });
  await page.evaluate(() => window.switchChatChannel('announcements'));

  // Open the modal before interacting with its controls so focus/visibility behavior matches real use.
  await page.locator('#announcementComposerToggle').click();
  await expect(page.locator('#adminMsgRecipientType')).toHaveCount(1);
  await expect(page.locator('#adminMsgReason')).toBeVisible();

  // The native select is intentionally hidden by SCMS's custom-select enhancement.
  // Set its backing value and dispatch change to exercise the preview handler.
  await page.locator('#adminMsgRecipientType').evaluate((select) => {
    select.value = 'all_staff';
    select.dispatchEvent(new Event('change', { bubbles: true }));
  });
  await expect.poll(async () => (await calls(page, 'getChatRecipientPreview')).length).toBeGreaterThan(0);
  await expect(page.locator('#adminMsgRoutingStatus')).toHaveClass(/verified/);
  await page.locator('#adminMsgReason').fill('Staff operations update');
  await page.locator('#adminMsgBody').fill('Please review the updated duty schedule.');
  await expect(page.locator('#adminMsgSendBtn')).toBeEnabled();
  await page.locator('#adminMsgSendBtn').click();

  await expect.poll(async () => (await calls(page, 'createStaffAnnouncement')).length).toBe(1);
  expect((await calls(page, 'createStaffAnnouncement'))[0].args).toEqual([
    'all_staff',
    null,
    'announcement',
    'Staff operations update',
    'Please review the updated duty schedule.'
  ]);
});

test('channel workspaces rely on the persistent channel tabs instead of a duplicate Back button', async ({ page }) => {
  await mountSmartChat(page);
  for (const channel of ['announcements', 'tickets', 'events', 'departments']) {
    await page.evaluate((id) => window.switchChatChannel(id), channel);
    await expect(page.locator('.smart-chat-channel-back')).toHaveCount(0);
    await expect(page.locator('#smartChatQuickNav .smart-chat-quick-channel.active')).toHaveAttribute('data-chat-quick-channel', channel);
  }
});

test('sent and received Staff Chat messages use distinct readable bubble surfaces', async ({ page }) => {
  await mountSmartChat(page);
  await page.locator('#chatInput').fill('Outgoing contrast regression');
  await page.locator('#chatSendBtn').click();
  const received = page.locator('#chatStream .chat-bubble-row.theirs .chat-bubble').first();
  const sent = page.locator('#chatStream .chat-bubble-row.mine .chat-bubble').last();
  await expect(received).toContainText('Staff hello');
  await expect(sent).toContainText('Outgoing contrast regression');
  const surfaces = await page.evaluate(() => {
    const receivedBubble = document.querySelector('#chatStream .chat-bubble-row.theirs .chat-bubble');
    const sentBubble = [...document.querySelectorAll('#chatStream .chat-bubble-row.mine .chat-bubble')].at(-1);
    return {
      received: receivedBubble ? getComputedStyle(receivedBubble).backgroundColor : null,
      sent: sentBubble ? getComputedStyle(sentBubble).backgroundColor : null
    };
  });
  expect(surfaces.received).toBeTruthy();
  expect(surfaces.sent).toBeTruthy();
  expect(surfaces.sent).not.toBe(surfaces.received);
});


test('mobile Staff Chat list panes remain independently scrollable when populated', async ({ page }) => {
  await mountSmartChat(page);
  await page.setViewportSize({ width: 390, height: 844 });

  await page.evaluate(() => {
    window.API.getDirectStaffDirectory = async () => Array.from({ length: 28 }, (_, i) => ({
      teacher_id: `teacher-${i + 1}`,
      teacher_name: `Staff Member ${i + 1}`,
      role: 'Teacher',
      status: 'active'
    }));
    window.API.getDirectConversations = async () => [];
  });
  await page.evaluate(() => window.switchChatChannel('direct'));
  const directory = page.locator('#directConversationList');
  await expect(directory.locator('.smart-chat-directory-item')).toHaveCount(28);
  const directoryScroll = await directory.evaluate((el) => {
    const before = el.scrollTop;
    el.scrollTop = el.scrollHeight;
    return { overflowY: getComputedStyle(el).overflowY, clientHeight: el.clientHeight, scrollHeight: el.scrollHeight, moved: el.scrollTop > before };
  });
  expect(directoryScroll.overflowY).toBe('auto');
  expect(directoryScroll.clientHeight).toBeGreaterThan(0);
  expect(directoryScroll.scrollHeight).toBeGreaterThan(directoryScroll.clientHeight);
  expect(directoryScroll.moved).toBe(true);

  await page.evaluate(() => {
    window.API.getStaffAnnouncements = async () => Array.from({ length: 24 }, (_, i) => ({
      id: `00000000-0000-4000-8000-${String(i + 1).padStart(12, '0')}`,
      message_type: 'notice',
      reason: `School update ${i + 1}`,
      body: `Announcement body ${i + 1}`,
      created_at: '2026-10-10T08:00:00.000Z'
    }));
    window.switchChatChannel('announcements');
  });
  const announcements = page.locator('#announcementList');
  await expect(announcements.locator('.smart-chat-announcement-card')).toHaveCount(24);
  // Mobile opens the first announcement automatically; return to the list pane before testing its scroll area.
  await page.evaluate(() => window._clearAnnouncementSelection());
  const announcementScroll = await announcements.evaluate((el) => {
    const before = el.scrollTop;
    el.scrollTop = el.scrollHeight;
    return { overflowY: getComputedStyle(el).overflowY, clientHeight: el.clientHeight, scrollHeight: el.scrollHeight, moved: el.scrollTop > before };
  });
  expect(announcementScroll.overflowY).toBe('auto');
  expect(announcementScroll.clientHeight).toBeGreaterThan(0);
  expect(announcementScroll.scrollHeight).toBeGreaterThan(announcementScroll.clientHeight);
  expect(announcementScroll.moved).toBe(true);

  await page.evaluate(() => {
    window.API.getInquiryTickets = async () => Array.from({ length: 24 }, (_, i) => ({
      id: i + 100,
      subject: `Parent request ${i + 1}`,
      status: 'OPEN',
      priority: 'NORMAL',
      created_at: '2026-10-10T08:00:00.000Z',
      unread_count: 0
    }));
    window.switchChatChannel('tickets');
  });
  const tickets = page.locator('#inquiryTicketList');
  await expect(tickets.locator('.smart-chat-channel-card')).toHaveCount(24);
  const ticketScroll = await tickets.evaluate((el) => {
    const before = el.scrollTop;
    el.scrollTop = el.scrollHeight;
    return { overflowY: getComputedStyle(el).overflowY, clientHeight: el.clientHeight, scrollHeight: el.scrollHeight, moved: el.scrollTop > before };
  });
  expect(ticketScroll.overflowY).toBe('auto');
  expect(ticketScroll.clientHeight).toBeGreaterThan(0);
  expect(ticketScroll.scrollHeight).toBeGreaterThan(ticketScroll.clientHeight);
  expect(ticketScroll.moved).toBe(true);
});



test('mobile one-to-one chat keeps message stream scrollable and composer visible', async ({ page }) => {
  await mountSmartChat(page);
  await page.setViewportSize({ width: 390, height: 844 });
  await page.evaluate(() => {
    window.API.getDirectStaffDirectory = async () => [
      { teacher_id: 'teacher-2', teacher_name: 'Other Teacher', role: 'Teacher', status: 'active', photo_url: null }
    ];
    window.API.getDirectConversations = async () => [];
    window.API.openDirectConversation = async (teacherId) => ({
      ok: true,
      conversation_id: 42,
      peer: { teacher_id: teacherId, teacher_name: 'Other Teacher', role: 'Teacher', photo_url: null }
    });
    window.API.getDirectMessages = async () => Array.from({ length: 35 }, (_, i) => ({
      id: i + 1,
      conversation_id: 42,
      sender_teacher_id: i % 2 ? 'teacher-2' : (window.APP?.teacher_id || 'current-user'),
      text: `Private message ${i + 1} — mobile scroll regression fixture`,
      created_at: new Date(Date.now() - (35 - i) * 60000).toISOString()
    }));
    window.API.markDirectRead = async () => ({ ok: true });
  });
  await page.evaluate(() => window.switchChatChannel('direct'));
  await page.locator('#directConversationList .smart-chat-directory-item').first().waitFor();
  await page.evaluate(() => window.openDirectChat('teacher-2'));

  const shell = page.locator('#page-chat .smart-chat-direct-shell');
  await expect(shell).toHaveClass(/has-selection/);
  await expect(page.locator('#page-chat .smart-chat-direct-list')).toBeHidden();
  const conversation = page.locator('#page-chat .smart-chat-direct-conversation');
  const stream = page.locator('#directMessageStream');
  const composer = page.locator('#page-chat .smart-chat-direct-composer');
  await expect(page.locator('#directConversationHead')).toContainText('Other Teacher');
  await expect(stream.locator('.chat-bubble-row')).toHaveCount(35);
  await expect(composer).toBeVisible();
  await expect(page.locator('#directChatInput')).toBeEnabled();
  await expect(page.locator('#directChatSendBtn')).toBeEnabled();

  const geometry = await page.evaluate(() => {
    const shellEl = document.querySelector('#page-chat .smart-chat-direct-shell');
    const conversationEl = document.querySelector('#page-chat .smart-chat-direct-conversation');
    const streamEl = document.querySelector('#directMessageStream');
    const composerEl = document.querySelector('#page-chat .smart-chat-direct-composer');
    const rect = el => { const r = el.getBoundingClientRect(); return { top: r.top, bottom: r.bottom, height: r.height }; };
    const before = streamEl.scrollTop;
    streamEl.scrollTop = 0;
    const scrollable = streamEl.scrollHeight > streamEl.clientHeight && streamEl.scrollTop < before;
    return {
      shell: rect(shellEl), conversation: rect(conversationEl), stream: rect(streamEl), composer: rect(composerEl),
      streamOverflowY: getComputedStyle(streamEl).overflowY,
      conversationRadius: getComputedStyle(conversationEl).borderTopLeftRadius,
      streamScrollHeight: streamEl.scrollHeight, streamClientHeight: streamEl.clientHeight,
      scrollable,
      viewportHeight: window.innerHeight
    };
  });
  // The selected mobile 1-on-1 conversation should use more of the phone
  // viewport and keep the conversation card corners visibly rounded.
  expect(geometry.conversation.height).toBeGreaterThan(geometry.viewportHeight - 170);
  expect(geometry.conversationRadius).toBe('18px');
  expect(geometry.composer.height).toBeGreaterThan(0);
  expect(geometry.composer.bottom).toBeLessThanOrEqual(geometry.viewportHeight + 2);
  expect(geometry.streamOverflowY).toBe('auto');
  expect(geometry.streamScrollHeight).toBeGreaterThan(geometry.streamClientHeight);
  expect(geometry.scrollable).toBe(true);
});

test('Direct Chat uses existing teacher profile photos with a safe initials fallback', async ({ page }) => {
  await mountSmartChat(page);
  const photoUrl = 'https://profiles.example.test/other-teacher.svg';
  await page.route('https://profiles.example.test/**', (route) => route.fulfill({
    status: 200,
    contentType: 'image/svg+xml',
    body: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 10 10"><circle cx="5" cy="5" r="5" fill="#777"/></svg>'
  }));
  await page.evaluate((url) => {
    window.API.getDirectStaffDirectory = async () => [
      { teacher_id: 'teacher-2', teacher_name: 'Other Teacher', role: 'Teacher', photo_url: url },
      { teacher_id: 'teacher-3', teacher_name: 'No Photo', role: 'Teacher', photo_url: 'javascript:alert(1)' }
    ];
    window.API.getDirectConversations = async () => [{
      conversation_id: 21, teacher_id: 'teacher-2', teacher_name: 'Other Teacher',
      role: 'Teacher', photo_url: url, last_message: 'Private hello', unread_count: 0
    }];
    window.API.openDirectConversation = async (teacherId) => ({
      ok: true,
      conversation_id: 21,
      peer: { teacher_id: teacherId, teacher_name: 'Other Teacher', role: 'Teacher', photo_url: url }
    });
  }, photoUrl);
  await page.evaluate(() => window.switchChatChannel('direct'));

  const contact = page.locator('#directConversationList .smart-chat-directory-item').first();
  await expect(contact.locator('.smart-chat-profile-photo')).toHaveAttribute('src', photoUrl);
  const fallbackContact = page.locator('#directConversationList .smart-chat-directory-item').nth(1);
  await expect(fallbackContact.locator('.smart-chat-avatar-initial')).toHaveText('N');
  await expect(fallbackContact.locator('.smart-chat-profile-photo')).toHaveCount(0);

  await expect(page.locator('#directConversationList .smart-chat-profile-photo')).toHaveAttribute('src', photoUrl);
  await page.evaluate(() => window.openDirectChat('teacher-2'));
  await expect(page.locator('#directConversationHead .smart-chat-profile-photo')).toHaveAttribute('src', photoUrl);
});



test('Direct Chat header stays compact and renders only one peer identity', async ({ page }) => {
  await page.setViewportSize({ width: 390, height: 844 });
  await mountSmartChat(page);
  await page.evaluate(() => window.switchChatChannel('direct'));
  await page.evaluate(() => window.openDirectChat('teacher-2'));
  const head = page.locator('#directConversationHead');
  await expect(head.locator('.smart-chat-mobile-back')).toHaveCount(1);
  await expect(head.locator('.smart-chat-direct-avatar')).toHaveCount(1);
  await expect(head.locator('strong')).toHaveCount(1);
  await expect(head.locator('.smart-chat-verified-pill')).toHaveCount(0);
  const geometry = await head.evaluate(el => ({ height: el.getBoundingClientRect().height, width: el.getBoundingClientRect().width }));
  expect(geometry.height).toBeLessThanOrEqual(54);
  expect(geometry.width).toBeGreaterThan(0);
});


test('Department creation modal selects existing staff and assigns them to the new channel', async ({ page }) => {
  await mountSmartChat(page);
  await page.evaluate(() => {
    window.APP.is_admin = true;
    window.switchChatChannel('departments');
  });
  await expect(page.locator('#departmentList')).toContainText('Science Department');
  await page.locator('#departmentComposerToggle').click();
  const modal = page.locator('#departmentComposerOverlay');
  await expect(modal).toBeVisible();
  await expect(page.locator('#departmentList')).toContainText('Science Department');
  await modal.locator('#departmentAdminName').fill('Math Department');
  await expect(modal.locator('#departmentAdminCode')).toHaveValue('MATH_DEPARTMENT');
  await modal.locator('input[name="departmentMember"][value="teacher-2"]').check();
  await modal.locator('#departmentCreateSubmit').click();
  await expect.poll(async () => (await calls(page, 'adminUpsertDepartment')).length).toBe(1);
  await expect.poll(async () => (await calls(page, 'adminSetDepartmentMembers')).length).toBe(1);
  expect((await calls(page, 'adminUpsertDepartment'))[0].args).toEqual(['MATH_DEPARTMENT', 'Math Department', true]);
  expect((await calls(page, 'adminSetDepartmentMembers'))[0].args).toEqual([52, ['teacher-2']]);
  await expect(page.locator('#departmentComposerOverlay')).toHaveCount(0);
  await expect(page.locator('#departmentList')).toContainText('Science Department');
});



test('Staff Chat preserves the last successful contact and announcement data on transient refresh errors', async ({ page }) => {
  await mountSmartChat(page);
  await page.evaluate(() => window.switchChatChannel('direct'));
  await expect(page.locator('#directConversationList')).toContainText('Other Teacher');
  await page.evaluate(() => {
    window.API.getDirectStaffDirectory = async () => { throw new Error('temporary_directory_error'); };
    window._loadDirectWorkspace();
  });
  await expect(page.locator('#directConversationList')).toContainText('Other Teacher');

  await page.evaluate(() => window.switchChatChannel('announcements'));
  await expect(page.locator('#announcementList')).toContainText('Read this announcement');
  await page.evaluate(() => {
    window.API.getStaffAnnouncements = async () => { throw new Error('temporary_announcement_error'); };
    window._loadAnnouncementWorkspace(false);
  });
  await expect(page.locator('#announcementList')).toContainText('Read this announcement');
});

test('cached Staff Chat lists remain visible while refresh requests are pending', async ({ page }) => {
  await mountSmartChat(page);

  await page.evaluate(() => window.switchChatChannel('direct'));
  await expect(page.locator('#directConversationList')).toContainText('Other Teacher');
  await page.evaluate(() => {
    window.API.getDirectStaffDirectory = () => new Promise(() => {});
    window.API.getDirectConversations = () => new Promise(() => {});
    window.switchChatChannel('staff');
    window.switchChatChannel('direct');
  });
  await expect(page.locator('#directConversationList')).toContainText('Other Teacher');

  await page.evaluate(() => {
    window.API.getGradeChats = async () => [{ grade_name: 'G1', unread_count: 0 }];
    window._showGradeWorkspace();
  });
  await expect(page.locator('#gradeList')).toContainText('G1');
  await page.evaluate(() => {
    window.API.getGradeChats = () => new Promise(() => {});
    window._showDepartmentWorkspace();
    window._showGradeWorkspace();
  });
  await expect(page.locator('#gradeList')).toContainText('G1');

  await page.evaluate(() => window.switchChatChannel('announcements'));
  await expect(page.locator('#announcementList')).toContainText('notice');
  await page.evaluate(() => {
    window.API.getStaffAnnouncements = () => new Promise(() => {});
    window.switchChatChannel('staff');
    window.switchChatChannel('announcements');
  });
  await expect(page.locator('#announcementList')).toContainText('notice');

  await page.evaluate(() => window.switchChatChannel('departments'));
  await expect(page.locator('#departmentList')).toContainText('Science Department');
  await page.evaluate(() => {
    window.API.getDepartmentChats = () => new Promise(() => {});
    window.switchChatChannel('staff');
    window.switchChatChannel('departments');
  });
  await expect(page.locator('#departmentList')).toContainText('Science Department');

  await page.evaluate(() => window.switchChatChannel('tickets'));
  await expect(page.locator('#inquiryTicketList')).toContainText('Parent request');
  await page.evaluate(() => {
    window.API.getInquiryTickets = () => new Promise(() => {});
    window.switchChatChannel('staff');
    window.switchChatChannel('tickets');
  });
  await expect(page.locator('#inquiryTicketList')).toContainText('Parent request');

  await page.evaluate(() => window.switchChatChannel('events'));
  await expect(page.locator('#chatGroupList')).toContainText('Planning Group');
  await page.evaluate(() => {
    window.API.getChatGroups = () => new Promise(() => {});
    window.switchChatChannel('staff');
    window.switchChatChannel('events');
  });
  await expect(page.locator('#chatGroupList')).toContainText('Planning Group');
});


test('mobile Staff Chat directory, announcement, and ticket panes support touch scrolling', async ({ browser }) => {
  const context = await browser.newContext({
    viewport: { width: 390, height: 844 },
    deviceScaleFactor: 1,
    isMobile: true,
    hasTouch: true
  });
  const page = await context.newPage();
  try {
    await mountSmartChat(page);
    await page.evaluate(() => {
      window.API.getDirectStaffDirectory = async () => Array.from({ length: 28 }, (_, i) => ({
        teacher_id: `touch-teacher-${i + 1}`,
        teacher_name: `Touch Staff ${i + 1}`,
        role: 'Teacher',
        status: 'active'
      }));
      window.API.getDirectConversations = async () => [];
      window.API.getStaffAnnouncements = async () => Array.from({ length: 24 }, (_, i) => ({
        id: `00000000-0000-4000-8000-${String(i + 1).padStart(12, '0')}`,
        message_type: 'notice',
        reason: `Touch notice ${i + 1}`,
        body: `Touch announcement body ${i + 1}`,
        created_at: '2026-10-10T08:00:00.000Z'
      }));
      window.API.getInquiryTickets = async () => Array.from({ length: 24 }, (_, i) => ({
        id: i + 201,
        subject: `Touch ticket ${i + 1}`,
        status: 'OPEN',
        priority: 'NORMAL',
        created_at: '2026-10-10T08:00:00.000Z',
        unread_count: 0
      }));
    });

    const swipeUp = async (selector) => {
      const pane = page.locator(selector);
      await expect(pane).toBeVisible();
      await pane.scrollIntoViewIfNeeded();
      const box = await pane.boundingBox();
      expect(box).toBeTruthy();
      const metrics = await pane.evaluate(el => ({
        scrollTop: el.scrollTop,
        scrollHeight: el.scrollHeight,
        clientHeight: el.clientHeight,
        overflowY: getComputedStyle(el).overflowY,
        touchAction: getComputedStyle(el).touchAction
      }));
      expect(metrics.scrollHeight, `Expected ${selector} to contain overflowing content: ${JSON.stringify(metrics)}`).toBeGreaterThan(metrics.clientHeight);
      expect(['auto', 'scroll', 'overlay']).toContain(metrics.overflowY);
      expect(metrics.touchAction).toContain('pan-y');
      // Browser CI's CDP touch synthesis does not reliably dispatch a native
      // scroll gesture here. Verify the actual pane is scrollable independently;
      // physical-device swipe behavior still needs a real-device check.
      await pane.evaluate(el => { el.scrollTop = 0; });
      await pane.evaluate(el => { el.scrollTop = el.scrollHeight; });
      await expect.poll(() => pane.evaluate(el => el.scrollTop)).toBeGreaterThan(0);
    };

    await page.evaluate(() => window.switchChatChannel('direct'));
    await expect(page.locator('#directConversationList .smart-chat-directory-item')).toHaveCount(28);
    await swipeUp('#directConversationList');

    await page.evaluate(() => window.switchChatChannel('announcements'));
    await expect(page.locator('#announcementList .smart-chat-announcement-card')).toHaveCount(24);
    await page.evaluate(() => window._clearAnnouncementSelection());
    await swipeUp('#announcementList');

    await page.evaluate(() => window.switchChatChannel('tickets'));
    await expect(page.locator('#inquiryTicketList .smart-chat-channel-card')).toHaveCount(24);
    await swipeUp('#inquiryTicketList');
  } finally {
    await context.close();
  }
});


test('All Staff Chat preserves the draft and restores controls when sending fails', async ({ page }) => {
  await mountSmartChat(page);
  await page.evaluate(() => {
    window.API.sendChatMessage = async (...args) => {
      window.__chatTestCalls.push({ name: 'sendChatMessage', args });
      return { ok: false, error: 'simulated send rejection' };
    };
  });
  const input = page.locator('#chatInput');
  await input.fill('Keep this All Staff draft');
  await page.locator('#chatSendBtn').click();
  await expect.poll(async () => (await calls(page, 'sendChatMessage')).length).toBe(1);
  await expect(input).toHaveValue('Keep this All Staff draft');
  await expect(input).toBeEnabled();
  await expect(page.locator('#chatSendBtn')).toBeEnabled();
});

test('Inquiry Chat preserves the draft and restores controls when sending fails', async ({ page }) => {
  await mountSmartChat(page);
  await page.evaluate(() => {
    window.API.sendInquiryMessage = async (...args) => {
      window.__chatTestCalls.push({ name: 'sendInquiryMessage', args });
      return { ok: false, error: 'simulated send rejection' };
    };
    window.switchChatChannel('tickets');
  });
  await page.evaluate(() => window._openInquiryTicket(41));
  const input = page.locator('#inquiryChatInput');
  await input.fill('Keep this inquiry draft');
  await page.locator('#inquirySendBtn').click();
  await expect.poll(async () => (await calls(page, 'sendInquiryMessage')).length).toBe(1);
  await expect(input).toHaveValue('Keep this inquiry draft');
  await expect(input).toBeEnabled();
  await expect(page.locator('#inquirySendBtn')).toBeEnabled();
});

test('mobile All Staff message stream stays independently scrollable with long conversations', async ({ browser }) => {
  const context = await browser.newContext({
    viewport: { width: 390, height: 844 },
    deviceScaleFactor: 1,
    isMobile: true,
    hasTouch: true
  });
  const page = await context.newPage();
  try {
    await mountSmartChat(page);
    await page.evaluate(() => {
      window.API.getChatMessages = async () => Array.from({ length: 36 }, (_, i) => ({
        id: `staff-scroll-${i + 1}`,
        teacher_id: i % 2 ? 'teacher-2' : 'teacher-1',
        teacher_name: i % 2 ? 'Other Teacher' : 'Test Teacher',
        text: `Staff conversation message ${i + 1} — ${'long message content '.repeat(4)}`,
        created_at: new Date(Date.UTC(2026, 9, 10, 8, i)).toISOString()
      }));
      window.switchChatChannel('staff');
    });
    const stream = page.locator('#chatStream');
    await expect(stream.locator('.chat-bubble-row')).toHaveCount(36);
    const metrics = await stream.evaluate(el => ({
      scrollHeight: el.scrollHeight,
      clientHeight: el.clientHeight,
      overflowY: getComputedStyle(el).overflowY,
      touchAction: getComputedStyle(el).touchAction
    }));
    expect(metrics.scrollHeight, `All Staff stream should overflow: ${JSON.stringify(metrics)}`).toBeGreaterThan(metrics.clientHeight);
    expect(['auto', 'scroll', 'overlay']).toContain(metrics.overflowY);
    expect(metrics.touchAction).toContain('pan-y');
    await stream.evaluate(el => { el.scrollTop = el.scrollHeight; });
    await expect.poll(() => stream.evaluate(el => el.scrollTop)).toBeGreaterThan(0);
    await expect(page.locator('#chatComposer')).toBeVisible();
    await expect(page.locator('#chatInput')).toBeVisible();
  } finally {
    await context.close();
  }
});

test('Official Announcement send failure keeps the draft and restores the send control', async ({ page }) => {
  await mountSmartChat(page);
  await page.evaluate(() => {
    window.APP.is_admin = true;
    window.renderChat();
  });
  await page.evaluate(() => window.switchChatChannel('announcements'));
  await expect(page.locator('#announcementComposerToggle')).toBeVisible();
  await page.locator('#announcementComposerToggle').click();
  await expect(page.locator('#adminMsgBody')).toBeVisible();
  await page.locator('#adminMsgRecipientType').selectOption('all_staff');
  await page.locator('#adminMsgRecipientType').dispatchEvent('change');
  await page.locator('#adminMsgBody').fill('Keep this official announcement draft');
  await expect(page.locator('#adminMsgSendBtn')).toBeEnabled();
  await page.evaluate(() => {
    window.API.createStaffAnnouncement = async (...args) => {
      window.__chatTestCalls.push({ name: 'createStaffAnnouncement', args });
      return { ok: false, error: 'simulated announcement rejection' };
    };
  });
  await page.locator('#adminMsgSendBtn').click();
  await expect.poll(async () => (await calls(page, 'createStaffAnnouncement')).length).toBe(1);
  await expect(page.locator('#adminMsgBody')).toHaveValue('Keep this official announcement draft');
  await expect(page.locator('#adminMsgSendBtn')).toBeEnabled();
});


test('Mobile users can hide every channel, navigate hidden types without enabling tabs, and re-enable separately', async ({ page }) => {
  await page.setViewportSize({ width: 390, height: 844 });
  await mountSmartChat(page);
  const ids = ['staff', 'announcements', 'direct', 'departments', 'tickets', 'events'];
  for (const id of ids) {
    await page.evaluate((channel) => window._hideChatType(channel), id);
  }
  await expect(page.locator('#smartChatQuickNav .smart-chat-quick-channel')).toHaveCount(0);
  await page.evaluate(() => window._toggleChatTypeMenu());
  await expect(page.locator('#scChatTypeMenu .sc-chat-type-option')).toHaveCount(6);
  await page.locator('#scChatTypeMenu .sc-chat-type-option').filter({ hasText: 'Direct Messages' }).click();
  await expect(page.locator('.smart-chat-direct-shell')).toBeVisible();
  await expect(page.locator('[data-chat-quick-channel="direct"]')).toHaveCount(0);
  expect(await page.evaluate(() => JSON.parse(localStorage.getItem('scms_chat_visible_types') || '{}').direct)).toBe(false);
  await page.evaluate(() => window._toggleChatTypeMenu());
  await page.locator('#scChatTypeMenu .sc-chat-type-enable[aria-label*="Direct Messages"]').click();
  await expect(page.locator('[data-chat-quick-channel="direct"]')).toBeVisible();
  expect(await page.evaluate(() => JSON.parse(localStorage.getItem('scms_chat_visible_types') || '{}').direct)).toBe(true);
});

test('Desktop channel tabs fill the available row and the All Staff conversation is wider than its list', async ({ page }) => {
  await page.setViewportSize({ width: 1440, height: 900 });
  await mountSmartChat(page);
  await expect(page.locator('.smart-chat-identity')).toHaveCount(0);
  await expect(page.locator('.smart-chat-mode-switch')).toBeVisible();
  await expect(page.locator('.smart-chat-quick-channel-hide:visible')).toHaveCount(0);
  const layout = await page.evaluate(() => {
    const track = document.querySelector('.smart-chat-quick-nav-track');
    const conversation = document.querySelector('.smart-chat-conversation');
    const channelList = document.querySelector('.smart-chat-channel-list');
    return {
      columns: track ? getComputedStyle(track).gridTemplateColumns.split(' ').length : 0,
      trackWidth: track?.getBoundingClientRect().width || 0,
      conversationWidth: conversation?.getBoundingClientRect().width || 0,
      channelListWidth: channelList?.getBoundingClientRect().width || 0,
      overflowWidth: track ? track.scrollWidth - track.clientWidth : 0
    };
  });
  expect(layout.columns).toBe(6);
  expect(layout.trackWidth).toBeGreaterThan(700);
  expect(layout.conversationWidth).toBeGreaterThan(layout.channelListWidth * 2);
  expect(layout.overflowWidth).toBeLessThanOrEqual(1);
});


test('mobile Chat arrow toggles fullscreen off and on without changing the active page', async ({ page }) => {
  await mountSmartChat(page);
  await page.setViewportSize({ width: 360, height: 844 });
  // The onboarding tour can appear after the app shell mounts; dismiss it before interaction.
  const onboardingSkip = page.getByRole('button', { name: 'Skip' });
  if (await onboardingSkip.isVisible().catch(() => false)) await onboardingSkip.click({ force: true });
  await expect(page.locator('#tourOverlay')).toBeHidden();
  await expect(page.locator('html')).toHaveClass(/scms-chat-workspace/);
  await expect(page.locator('.sc-chat-topbar')).toBeVisible();

  await page.locator('.sc-chat-topbar .sc-chat-top-action').first().click();
  await expect(page.locator('html')).not.toHaveClass(/scms-chat-workspace/);
  await expect(page.locator('.sc-chat-topbar')).toBeHidden();
  await expect(page.locator('.smart-chat-nav-back')).toBeVisible();
  await expect(page.locator('.smart-chat-nav-icon')).toHaveText('›');

  const headerLayout = await page.evaluate(() => {
    const button = document.querySelector('#page-chat .smart-chat-nav-back');
    const title = document.querySelector('#page-chat .smart-chat-hero .page-title');
    if (!button || !title) return null;
    const b = button.getBoundingClientRect();
    const t = title.getBoundingClientRect();
    return {
      buttonWidth: b.width,
      buttonHeight: b.height,
      buttonRight: b.right,
      titleLeft: t.left,
      titleRight: t.right,
      titleWidth: t.width,
      viewportWidth: window.innerWidth
    };
  });
  expect(headerLayout).not.toBeNull();
  expect(headerLayout.buttonWidth).toBeLessThanOrEqual(36);
  expect(headerLayout.buttonHeight).toBeLessThanOrEqual(36);
  expect(headerLayout.titleLeft).toBeGreaterThan(headerLayout.buttonRight);
  expect(headerLayout.titleWidth).toBeGreaterThanOrEqual(120);
  expect(headerLayout.titleRight).toBeLessThanOrEqual(headerLayout.viewportWidth + 1);

  await page.locator('.smart-chat-nav-back').click();
  await expect(page.locator('html')).toHaveClass(/scms-chat-workspace/);
  await expect(page.locator('.sc-chat-topbar')).toBeVisible();
  await expect(page.locator('.smart-chat-nav-icon')).toHaveText('‹');
  await expect.poll(() => page.evaluate(() => window.APP.currentPage)).toBe('chat');
});


test('Group Chat preserves unread count when the server rejects mark-read', async ({ page }) => {
  await mountSmartChat(page);
  await page.evaluate(() => {
    window.API.getChatGroups = async () => [{ id: 31, name: 'Planning Group', group_type: 'PROJECT', status: 'OPEN', unread_count: 3 }];
    window.API.markChatGroupRead = async (...args) => {
      window.__chatTestCalls.push({ name: 'markChatGroupRead', args });
      return { ok: false, error: 'simulated read rejection' };
    };
    window.switchChatChannel('events');
  });
  await expect(page.locator('#chatGroupList')).toContainText('Planning Group');
  await page.evaluate(() => window._openChatGroup(31));
  await expect.poll(async () => (await calls(page, 'markChatGroupRead')).length).toBe(1);
  await expect(page.locator('#chatGroupList').locator('.smart-chat-channel-card').filter({ hasText: 'Planning Group' })).toContainText('3');
});

test('Group Chat shows retry UI when loading the group list fails', async ({ page }) => {
  await mountSmartChat(page);
  await page.evaluate(async () => {
    // Mount the actual group-list DOM first; Chat may restore a different channel.
    window.API.getChatGroups = async () => [];
    window.renderChatGroups();
    await window._loadChatGroups(false);
    // Clear cached rows so the failed refresh must render its error/retry state.
    window.API.getChatGroups = async () => { throw new Error('simulated group-list failure'); };
    await window._loadChatGroups(false);
  });
  await expect(page.locator('#chatGroupList .chat-error')).toBeVisible();
  await expect(page.locator('#chatGroupList')).toContainText('Retry');
});


test('Direct Chat preserves unread badge when mark-read is rejected', async ({ page }) => {
  await mountSmartChat(page);
  await page.evaluate(() => {
    window.API.markDirectRead = async (...args) => {
      window.__chatTestCalls.push({ name: 'markDirectRead', args });
      return { ok: false, error: 'simulated read rejection' };
    };
    window.switchChatChannel('direct');
  });
  await page.evaluate(() => window.openDirectChat('teacher-2'));
  await expect.poll(async () => (await calls(page, 'markDirectRead')).length).toBe(1);
  await expect(page.locator('#directConversationList .smart-chat-unread')).toContainText('1');
  await expect(page.locator('#directMessageStream .chat-error')).toHaveCount(0);
});

test('Direct Chat clears unread badge only after mark-read succeeds', async ({ page }) => {
  await mountSmartChat(page);
  await page.evaluate(() => {
    window.API.markDirectRead = async (...args) => {
      window.__chatTestCalls.push({ name: 'markDirectRead', args });
      return { ok: true };
    };
    window.switchChatChannel('direct');
  });
  await page.evaluate(() => window.openDirectChat('teacher-2'));
  await expect.poll(async () => (await calls(page, 'markDirectRead')).length).toBe(1);
  await expect(page.locator('#directConversationList .smart-chat-unread')).toHaveCount(0);
});

test('Inquiry Chat preserves unread count when mark-read is rejected', async ({ page }) => {
  await mountSmartChat(page);
  await page.evaluate(() => {
    window.API.getInquiryTickets = async () => [{
      id: 41, subject: 'Parent request', status: 'OPEN', priority: 'NORMAL', unread_count: 4
    }];
    window.API.markInquiryRead = async (...args) => {
      window.__chatTestCalls.push({ name: 'markInquiryRead', args });
      return { ok: false, error: 'simulated read rejection' };
    };
    window.switchChatChannel('tickets');
  });
  await expect(page.locator('#inquiryTicketList')).toContainText('Parent request');
  await page.evaluate(() => window._openInquiryTicket(41));
  await expect.poll(async () => (await calls(page, 'markInquiryRead')).length).toBeGreaterThan(0);
  await expect(page.locator('#inquiryTicketList .smart-chat-unread')).toContainText('4');
});

test('Inquiry Chat clears unread count only after mark-read succeeds', async ({ page }) => {
  await mountSmartChat(page);
  await page.evaluate(() => {
    window.API.getInquiryTickets = async () => [{
      id: 41, subject: 'Parent request', status: 'OPEN', priority: 'NORMAL', unread_count: 4
    }];
    window.API.markInquiryRead = async (...args) => {
      window.__chatTestCalls.push({ name: 'markInquiryRead', args });
      return { ok: true };
    };
    window.switchChatChannel('tickets');
  });
  await expect(page.locator('#inquiryTicketList')).toContainText('Parent request');
  await page.evaluate(() => window._openInquiryTicket(41));
  await expect.poll(async () => (await calls(page, 'markInquiryRead')).length).toBeGreaterThan(0);
  await expect(page.locator('#inquiryTicketList .smart-chat-unread')).toHaveCount(0);
});

test('Inquiry Chat shows retry UI on open failure and recovers without stale messages', async ({ page }) => {
  await mountSmartChat(page);
  await page.evaluate(() => {
    let attempts = 0;
    window.API.openInquiryTicket = async (...args) => {
      window.__chatTestCalls.push({ name: 'openInquiryTicket', args });
      attempts += 1;
      if (attempts === 1) return { ok: false, error: 'simulated ticket open failure' };
      return {
        ok: true,
        ticket: { id: 41, subject: 'Parent request', status: 'OPEN', priority: 'NORMAL' },
        messages: [{ id: 99, sender_teacher_name: 'Other Teacher', body: 'Recovered ticket message', created_at: '2026-10-11T08:00:00Z' }]
      };
    };
    window.switchChatChannel('tickets');
  });
  await expect(page.locator('#inquiryTicketList')).toContainText('Parent request');
  await page.evaluate(() => window._openInquiryTicket(41));
  await expect(page.locator('#inquiryMessageStream .chat-error')).toBeVisible();
  await expect(page.locator('#inquiryChatInput')).toBeDisabled();
  await page.locator('#inquiryMessageStream .chat-error button').click();
  await expect(page.locator('#inquiryMessageStream')).toContainText('Recovered ticket message');
  await expect(page.locator('#inquiryMessageStream .chat-error')).toHaveCount(0);
  await expect(page.locator('#inquiryChatInput')).toBeEnabled();
});


test('Official Announcements plus opens a fixed modal without shifting the mobile workspace', async ({ page }) => {
  await page.setViewportSize({ width: 390, height: 844 });
  await mountSmartChat(page, false);
  await page.evaluate(() => {
    window.APP.is_admin = true;
    // The saved Chat mode may be AI; explicitly enter School Chat before selecting
    // the Official Announcements channel so this test exercises the intended workspace.
    window.switchChatMode('school');
    window.renderChat();
    window.switchChatChannel('announcements');
  });

  const plus = page.locator('#announcementComposerToggleMobile');
  await expect(plus).toBeVisible();
  await expect(page.locator('#announcementList .smart-chat-announcement-card')).toHaveCount(1);
  await expect(page.locator('#announcementStream .smart-chat-announcement-detail')).toBeVisible();
  // Ensure the target control is already in view before taking geometry measurements.
  // Otherwise Playwright's click auto-scroll can be mistaken for a modal layout shift.
  await plus.scrollIntoViewIfNeeded();
  const before = await page.evaluate(() => {
    const shell = document.querySelector('.smart-chat-announcement-shell');
    const list = document.querySelector('#announcementList');
    const detail = document.querySelector('#announcementStream');
    const rect = (element) => { const r = element.getBoundingClientRect(); return { x: r.x, y: r.y, width: r.width, height: r.height }; };
    return { shell: rect(shell), list: rect(list), detail: rect(detail) };
  });

  // Force the already-visible button activation so Playwright does not auto-scroll the page
  // between the baseline and post-open geometry measurements. The real click handler still runs.
  await plus.evaluate((button) => button.click());
  await expect(page.locator('#announcementComposer')).toHaveCSS('position', 'fixed');
  await expect(page.locator('#announcementComposer .smart-chat-admin-card')).toBeVisible();
  await expect(page.locator('.smart-chat-composer-close')).toBeVisible();
  const after = await page.evaluate(() => {
    const shell = document.querySelector('.smart-chat-announcement-shell');
    const list = document.querySelector('#announcementList');
    const detail = document.querySelector('#announcementStream');
    const rect = (element) => { const r = element.getBoundingClientRect(); return { x: r.x, y: r.y, width: r.width, height: r.height }; };
    return { shell: rect(shell), list: rect(list), detail: rect(detail) };
  });
  expect(after).toEqual(before);

  await page.locator('.smart-chat-composer-close').click();
  await expect(page.locator('#announcementComposer')).toBeHidden();
  await expect(page.locator('html')).not.toHaveClass(/scms-announcement-composer-open/);
});


test('Department Chat preserves unread count when mark-read is rejected', async ({ page }) => {
  await mountSmartChat(page);
  await page.evaluate(() => {
    window.API.getDepartmentChats = async (...args) => {
      window.__chatTestCalls.push({ name: 'getDepartmentChats', args });
      return [{ id: 51, department_code: 'SCI', department_name: 'Science Department', is_active: true, unread_count: 3 }];
    };
    window.API.markDepartmentRead = async (...args) => {
      window.__chatTestCalls.push({ name: 'markDepartmentRead', args });
      return { ok: false, error: 'simulated read rejection' };
    };
    window.switchChatChannel('departments');
  });
  await expect(page.locator('#departmentList')).toContainText('Science Department');
  await page.locator('[data-testid="department-row-51"]').click();
  await expect.poll(async () => (await calls(page, 'markDepartmentRead')).length).toBe(1);
  await expect(page.locator('[data-testid="department-row-51"]')).toContainText('3');
});

test('Department Chat clears unread count only after mark-read succeeds', async ({ page }) => {
  await mountSmartChat(page);
  await page.evaluate(() => {
    window.API.getDepartmentChats = async (...args) => {
      window.__chatTestCalls.push({ name: 'getDepartmentChats', args });
      return [{ id: 51, department_code: 'SCI', department_name: 'Science Department', is_active: true, unread_count: 3 }];
    };
    window.API.markDepartmentRead = async (...args) => {
      window.__chatTestCalls.push({ name: 'markDepartmentRead', args });
      return { ok: true };
    };
    window.switchChatChannel('departments');
  });
  await expect(page.locator('#departmentList')).toContainText('Science Department');
  await page.locator('[data-testid="department-row-51"]').click();
  await expect.poll(async () => (await calls(page, 'markDepartmentRead')).length).toBe(1);
  await expect(page.locator('[data-testid="department-row-51"]')).not.toContainText('3');
});

test('Grade Chat preserves unread count when mark-read is rejected', async ({ page }) => {
  await mountSmartChat(page);
  await page.evaluate(() => {
    window.API.getGradeChats = async (...args) => {
      window.__chatTestCalls.push({ name: 'getGradeChats', args });
      return [{ grade_name: 'Grade 1', unread_count: 4 }];
    };
    window.API.markGradeRead = async (...args) => {
      window.__chatTestCalls.push({ name: 'markGradeRead', args });
      return { ok: false, error: 'simulated read rejection' };
    };
    window.switchChatChannel('departments');
    window._showGradeWorkspace();
  });
  await expect(page.locator('#gradeList')).toContainText('Grade 1');
  await page.locator('[data-testid="grade-row-Grade 1"]').click();
  await expect.poll(async () => (await calls(page, 'markGradeRead')).length).toBe(1);
  await expect(page.locator('[data-testid="grade-row-Grade 1"]')).toContainText('4');
});

test('Grade Chat clears unread count only after mark-read succeeds', async ({ page }) => {
  await mountSmartChat(page);
  await page.evaluate(() => {
    window.API.getGradeChats = async (...args) => {
      window.__chatTestCalls.push({ name: 'getGradeChats', args });
      return [{ grade_name: 'Grade 1', unread_count: 4 }];
    };
    window.API.markGradeRead = async (...args) => {
      window.__chatTestCalls.push({ name: 'markGradeRead', args });
      return { ok: true };
    };
    window.switchChatChannel('departments');
    window._showGradeWorkspace();
  });
  await expect(page.locator('#gradeList')).toContainText('Grade 1');
  await page.locator('[data-testid="grade-row-Grade 1"]').click();
  await expect.poll(async () => (await calls(page, 'markGradeRead')).length).toBe(1);
  await expect(page.locator('[data-testid="grade-row-Grade 1"]')).not.toContainText('4');
});


test('Department Chat read receipts update only the department that was opened', async ({ page }) => {
  await mountSmartChat(page);
  await page.evaluate(() => {
    window.__departmentReadResolvers = {};
    window.API.getDepartmentChats = async () => [
      { id: 51, department_code: 'SCI', department_name: 'Science Department', is_active: true, unread_count: 3 },
      { id: 52, department_code: 'ART', department_name: 'Arts Department', is_active: true, unread_count: 5 }
    ];
    window.API.openDepartmentChat = async (id) => ({
      ok: true,
      department: {
        id,
        department_code: id === 51 ? 'SCI' : 'ART',
        department_name: id === 51 ? 'Science Department' : 'Arts Department'
      },
      rows: []
    });
    window.API.markDepartmentRead = (id) => new Promise(resolve => {
      window.__departmentReadResolvers[id] = resolve;
    });
    window.switchChatChannel('departments');
  });

  await expect(page.locator('[data-testid="department-row-51"]')).toBeVisible();
  await page.locator('[data-testid="department-row-51"]').click();
  await expect.poll(() => page.evaluate(() => Boolean(window.__departmentReadResolvers[51]))).toBe(true);
  await page.locator('[data-testid="department-row-52"]').click();
  await expect.poll(() => page.evaluate(() => Boolean(window.__departmentReadResolvers[52]))).toBe(true);

  // The older receipt completes while Arts is selected; it must not clear Arts' unread badge.
  await page.evaluate(() => window.__departmentReadResolvers[51]({ ok: true }));
  await expect(page.locator('[data-testid="department-row-51"]')).not.toContainText('3');
  await expect(page.locator('[data-testid="department-row-52"]')).toContainText('5');

  await page.evaluate(() => window.__departmentReadResolvers[52]({ ok: true }));
  await expect(page.locator('[data-testid="department-row-52"]')).not.toContainText('5');
});

test('Grade Chat read receipts update only the grade that was opened', async ({ page }) => {
  await mountSmartChat(page);
  await page.evaluate(() => {
    window.__gradeReadResolvers = {};
    window.API.getGradeChats = async () => [
      { grade_name: 'Grade 1', unread_count: 3 },
      { grade_name: 'Grade 2', unread_count: 5 }
    ];
    window.API.openGradeChat = async (name) => ({ ok: true, grade_name: name, rows: [] });
    window.API.markGradeRead = (name) => new Promise(resolve => {
      window.__gradeReadResolvers[name] = resolve;
    });
    window.switchChatChannel('departments');
    window._showGradeWorkspace();
  });

  await expect(page.locator('[data-testid="grade-row-Grade 1"]')).toBeVisible();
  await page.locator('[data-testid="grade-row-Grade 1"]').click();
  await expect.poll(() => page.evaluate(() => Boolean(window.__gradeReadResolvers['Grade 1']))).toBe(true);
  await page.locator('[data-testid="grade-row-Grade 2"]').click();
  await expect.poll(() => page.evaluate(() => Boolean(window.__gradeReadResolvers['Grade 2']))).toBe(true);

  // The older receipt completes while Grade 2 is selected; it must not clear Grade 2's unread badge.
  await page.evaluate(() => window.__gradeReadResolvers['Grade 1']({ ok: true }));
  await expect(page.locator('[data-testid="grade-row-Grade 1"]')).not.toContainText('3');
  await expect(page.locator('[data-testid="grade-row-Grade 2"]')).toContainText('5');

  await page.evaluate(() => window.__gradeReadResolvers['Grade 2']({ ok: true }));
  await expect(page.locator('[data-testid="grade-row-Grade 2"]')).not.toContainText('5');
});

test('Official Announcements composer closes cleanly when switching channels', async ({ page }) => {
  await page.setViewportSize({ width: 390, height: 844 });
  await mountSmartChat(page, false);
  await page.evaluate(() => {
    window.APP.is_admin = true;
    window.renderChat();
    window.switchChatChannel('announcements');
  });
  await expect(page.locator('#announcementStream .smart-chat-announcement-detail')).toBeVisible();
  await expect(page.locator('#announcementComposerToggleMobile')).toBeVisible();
  await page.locator('#announcementComposerToggleMobile').click();
  await expect(page.locator('#announcementComposer')).toBeVisible();
  // Simulate an application-driven channel change; the modal correctly blocks pointer
  // interaction with the channel rail while it is open.
  await page.evaluate(() => window.switchChatChannel('direct'));
  await expect(page.locator('#announcementComposer')).toHaveCount(0);
  await expect(page.locator('html')).not.toHaveClass(/scms-announcement-composer-open/);
  await page.evaluate(() => window.switchChatChannel('announcements'));
  await expect(page.locator('#announcementComposer')).toBeHidden();
});

test('Hiding the active Official Announcements tab also clears its modal state', async ({ page }) => {
  await page.setViewportSize({ width: 390, height: 844 });
  await mountSmartChat(page, false);
  await page.evaluate(() => {
    window.APP.is_admin = true;
    window.renderChat();
    window.switchChatChannel('announcements');
  });
  await expect(page.locator('#announcementStream .smart-chat-announcement-detail')).toBeVisible();
  await expect(page.locator('#announcementComposerToggleMobile')).toBeVisible();
  await page.locator('#announcementComposerToggleMobile').click();
  await expect(page.locator('#announcementComposer')).toBeVisible();
  await page.evaluate(() => window._hideChatType('announcements'));
  await expect(page.locator('#announcementComposer')).toHaveCount(0);
  await expect(page.locator('html')).not.toHaveClass(/scms-announcement-composer-open/);
});


test('Official Announcement read failure preserves the unread marker', async ({ page }) => {
  await mountSmartChat(page, false);
  await page.evaluate(() => {
    window.API.getStaffAnnouncements = async () => [{
      id: '11111111-1111-4111-8111-111111111111',
      message_type: 'notice', reason: 'Unread announcement', body: 'Unread announcement body',
      created_at: '2026-10-10T08:00:00.000Z', read_at: null
    }];
    window.API.markStaffAnnouncementRead = async (...args) => {
      window.__chatTestCalls.push({ name: 'markStaffAnnouncementRead', args });
      return { ok: false, error: 'simulated read rejection' };
    };
    window.renderChat();
    window.switchChatChannel('announcements');
  });
  const card = page.locator('#announcementList .smart-chat-announcement-card');
  await expect(card).toContainText('Unread announcement');
  await card.click();
  await expect(page.locator('#announcementStream')).toContainText('Unread announcement body');
  await expect.poll(async () => (await calls(page, 'markStaffAnnouncementRead')).length).toBeGreaterThan(0);
  await expect(card.locator('.smart-chat-announcement-unread')).toBeVisible();
});

test('Late Official Announcement read receipts cannot overwrite the currently selected detail', async ({ page }) => {
  await mountSmartChat(page, false);
  await page.evaluate(() => {
    window.__announcementReadResolvers = {};
    window.API.getStaffAnnouncements = async () => [
      { id: '11111111-1111-4111-8111-111111111111', message_type: 'notice', reason: 'First notice', body: 'First announcement body', created_at: '2026-10-10T08:00:00.000Z', read_at: null },
      { id: '22222222-2222-4222-8222-222222222222', message_type: 'notice', reason: 'Second notice', body: 'Second announcement body', created_at: '2026-10-11T08:00:00.000Z', read_at: null }
    ];
    window.API.markStaffAnnouncementRead = (id) => new Promise(resolve => { window.__announcementReadResolvers[id] = resolve; });
    window.renderChat();
    window.switchChatChannel('announcements');
  });
  const cards = page.locator('#announcementList .smart-chat-announcement-card');
  await expect(cards).toHaveCount(2);
  await cards.nth(0).click();
  await expect(page.locator('#announcementStream')).toContainText('First announcement body');
  await cards.nth(1).click();
  await expect(page.locator('#announcementStream')).toContainText('Second announcement body');
  const selectedMeta = await page.locator('#announcementStream .smart-chat-preview-meta').textContent();
  await expect.poll(() => page.evaluate(() => Object.keys(window.__announcementReadResolvers).length)).toBe(2);
  await page.evaluate(() => window.__announcementReadResolvers['22222222-2222-4222-8222-222222222222']({ ok: true }));
  await page.evaluate(() => window.__announcementReadResolvers['11111111-1111-4111-8111-111111111111']({ ok: true }));
  await expect(page.locator('#announcementStream')).toContainText('Second announcement body');
  await expect(page.locator('#announcementStream .smart-chat-preview-meta')).toHaveText(selectedMeta);
});


test('Direct Chat unread badge ignores a stale refresh that returns after a successful read receipt', async ({ page }) => {
  await mountSmartChat(page);
  await page.evaluate(() => {
    window.API.getDirectConversations = async (...args) => {
      window.__chatTestCalls.push({ name: 'getDirectConversations', args });
      return [{ conversation_id: 21, teacher_id: 'teacher-2', teacher_name: 'Other Teacher', role: 'Teacher', last_message: 'Private hello', unread_count: 2 }];
    };
    window.switchChatChannel('direct');
  });
  await expect(page.locator('#directConversationList')).toContainText('Other Teacher');
  await page.evaluate(() => {
    window.__resolveStaleUnreadRefresh = null;
    window.API.getDirectConversations = (...args) => {
      window.__chatTestCalls.push({ name: 'getDirectConversationsStale', args });
      return new Promise(resolve => { window.__resolveStaleUnreadRefresh = resolve; });
    };
    window.__staleUnreadRefreshPromise = window._refreshChatChannelUnreadCounts();
  });
  await page.evaluate(() => window.openDirectChat('teacher-2'));
  await expect.poll(async () => (await calls(page, 'markDirectRead')).length).toBeGreaterThan(0);
  const badge = page.locator('[data-chat-quick-channel="direct"] .smart-chat-quick-channel-count');
  await expect(badge).toHaveText('');
  await page.evaluate(() => window.__resolveStaleUnreadRefresh([{
    conversation_id: 21, teacher_id: 'teacher-2', teacher_name: 'Other Teacher',
    role: 'Teacher', last_message: 'Private hello', unread_count: 2
  }]));
  await page.evaluate(() => window.__staleUnreadRefreshPromise);
  await expect(badge).toHaveText('');
});

test('All Staff initial message-load failure shows a retry state instead of a blank stream', async ({ page }) => {
  await mountSmartChat(page, false);
  await page.evaluate(() => {
    window.APP.chatMessages = [];
    window.API.getChatMessages = async () => { throw new Error('simulated initial load failure'); };
    window.renderChat();
    window.switchChatChannel('staff');
  });
  await expect(page.locator('#chatStream .chat-error')).toBeVisible();
  await expect(page.locator('#chatStream .chat-error')).toContainText(/retry|ပြန်ကြိုးစား/i);
  await expect(page.locator('#chatStream .chat-error button')).toBeVisible();
});


test('Official Announcement composer dismisses via Escape and backdrop without shifting mobile conversation scroll', async ({ browser }) => {
  const context = await browser.newContext({
    viewport: { width: 390, height: 844 },
    deviceScaleFactor: 1,
    isMobile: true,
    hasTouch: true
  });
  const page = await context.newPage();
  try {
    await mountSmartChat(page, false);
    await page.evaluate(() => {
      window.APP.is_admin = true;
      window.API.getStaffAnnouncements = async () => Array.from({ length: 24 }, (_, i) => ({
        id: `00000000-0000-4000-8000-${String(i + 1).padStart(12, '0')}`,
        message_type: 'notice',
        reason: `Modal scroll notice ${i + 1}`,
        body: `Modal scroll announcement body ${i + 1}`,
        created_at: '2026-10-10T08:00:00.000Z'
      }));
      window.switchChatMode('school');
      window.renderChat();
      window.switchChatChannel('announcements');
    });

    const list = page.locator('#announcementList');
    const stream = page.locator('#announcementStream');
    const plus = page.locator('#announcementComposerToggleMobile');
    await expect(list.locator('.smart-chat-announcement-card')).toHaveCount(24);
    await expect(plus).toBeVisible();

    // On mobile the announcement directory is a hidden desktop pane. Exercise
    // scroll preservation on the visible conversation stream instead.
    await stream.evaluate(el => {
      el.innerHTML = Array.from({ length: 24 }, (_, i) =>
        `<div class="chat-bubble received"><p>Long announcement detail ${i + 1}: preserve this conversation position.</p></div>`
      ).join('');
      el.style.height = '280px';
      el.style.minHeight = '0';
      el.style.maxHeight = '280px';
      el.style.flex = 'none';
      el.style.overflowY = 'scroll';
    });
    const streamMetrics = await stream.evaluate(el => ({
      clientHeight: el.clientHeight,
      scrollHeight: el.scrollHeight
    }));
    expect(streamMetrics.scrollHeight).toBeGreaterThan(streamMetrics.clientHeight);
    const initialScrollTop = await stream.evaluate(el => {
      el.scrollTop = el.scrollHeight;
      return el.scrollTop;
    });
    expect(initialScrollTop).toBeGreaterThan(0);

    await plus.click();
    await expect(page.locator('#announcementComposer')).toBeVisible();
    await expect(page.locator('#announcementComposer')).toHaveCSS('position', 'fixed');
    await expect.poll(() => stream.evaluate(el => el.scrollTop)).toBe(initialScrollTop);

    await page.keyboard.press('Escape');
    await expect(page.locator('#announcementComposer')).toBeHidden();
    await expect(page.locator('html')).not.toHaveClass(/scms-announcement-composer-open/);
    await expect.poll(() => stream.evaluate(el => el.scrollTop)).toBe(initialScrollTop);

    await plus.click();
    await expect(page.locator('#announcementComposer')).toBeVisible();
    // The top-left corner is backdrop padding, outside the centered admin card.
    await page.mouse.click(4, 4);
    await expect(page.locator('#announcementComposer')).toBeHidden();
    await expect(page.locator('html')).not.toHaveClass(/scms-announcement-composer-open/);
    await expect.poll(() => stream.evaluate(el => el.scrollTop)).toBe(initialScrollTop);
  } finally {
    await context.close();
  }
});


test('mobile Chat type switcher supports horizontal touch scrolling without duplicate quick-nav rails', async ({ browser }) => {
  const context = await browser.newContext({
    viewport: { width: 360, height: 844 },
    deviceScaleFactor: 1,
    isMobile: true,
    hasTouch: true
  });
  const page = await context.newPage();
  try {
    await mountSmartChat(page);
    const nav = page.locator('#smartChatQuickNav');
    const track = page.locator('#smartChatQuickNav .smart-chat-quick-nav-track');
    await expect(nav).toBeVisible();
    await expect(page.locator('#smartChatQuickNav')).toHaveCount(1);
    await expect(track.locator('.smart-chat-quick-channel')).toHaveCount(6);

    const before = await track.evaluate(el => ({
      clientWidth: el.clientWidth,
      scrollWidth: el.scrollWidth,
      scrollLeft: el.scrollLeft,
      overflowX: getComputedStyle(el).overflowX,
      touchAction: getComputedStyle(el).touchAction
    }));
    expect(before.scrollWidth, `Mobile Chat type rail should overflow horizontally: ${JSON.stringify(before)}`).toBeGreaterThan(before.clientWidth);
    expect(['auto', 'scroll', 'overlay']).toContain(before.overflowX);
    expect(before.touchAction).toContain('pan-x');

    await track.evaluate(el => { el.scrollLeft = el.scrollWidth; });
    await expect.poll(() => track.evaluate(el => el.scrollLeft)).toBeGreaterThan(0);
    await expect(page.locator('#smartChatQuickNav .smart-chat-quick-channel')).toHaveCount(6);
  } finally {
    await context.close();
  }
});

test('mobile Official Announcement composer overlays the visible workspace and closes through all dismissal paths', async ({ page }) => {
  await page.setViewportSize({ width: 390, height: 844 });
  await mountSmartChat(page, false);
  await page.evaluate(() => {
    window.APP.is_admin = true;
    // Explicitly enter School Chat; the saved mode can otherwise be AI Chat.
    window.switchChatMode('school');
    window.renderChat();
    window.switchChatChannel('announcements');
  });

  const overlay = page.locator('#announcementComposer');
  // On mobile, the directory/list is intentionally hidden while the detail workspace is active.
  // Assert against the visible stream instead of expecting the desktop list pane to be visible.
  const toggle = page.locator('#announcementComposerToggleMobile');
  const stream = page.locator('#announcementStream');
  await expect(toggle).toBeVisible();
  await expect(stream).toBeVisible();
  await expect(overlay).toBeHidden();

  const streamBefore = await stream.evaluate(el => {
    const r = el.getBoundingClientRect();
    return { x: r.x, y: r.y, width: r.width, height: r.height };
  });

  // Avoid Playwright's automatic scroll-into-view adjustment; this test measures
  // whether opening the overlay itself shifts the workspace, not test-runner scrolling.
  await toggle.evaluate(el => el.click());
  await expect(overlay).toBeVisible();
  await expect(overlay.locator('.smart-chat-admin-card')).toBeVisible();
  await expect(toggle).toHaveAttribute('aria-expanded', 'true');

  const overlayLayout = await overlay.evaluate(el => {
    const r = el.getBoundingClientRect();
    return {
      position: getComputedStyle(el).position,
      x: r.x, y: r.y, width: r.width, height: r.height,
      viewportWidth: window.innerWidth, viewportHeight: window.innerHeight
    };
  });
  expect(overlayLayout.position).toBe('fixed');
  expect(await overlay.evaluate(el => el.parentElement.tagName)).toBe('BODY');
  expect(Math.abs(overlayLayout.x)).toBeLessThanOrEqual(1);
  expect(Math.abs(overlayLayout.y)).toBeLessThanOrEqual(1);
  expect(Math.abs(overlayLayout.width - overlayLayout.viewportWidth)).toBeLessThanOrEqual(1);
  expect(Math.abs(overlayLayout.height - overlayLayout.viewportHeight)).toBeLessThanOrEqual(1);

  const streamAfterOpen = await stream.evaluate(el => {
    const r = el.getBoundingClientRect();
    return { x: r.x, y: r.y, width: r.width, height: r.height };
  });
  expect(streamAfterOpen).toEqual(streamBefore);

  // Tapping the dimmed backdrop should dismiss the overlay without reflowing the visible workspace.
  await overlay.click({ position: { x: 3, y: 3 } });
  await expect(overlay).toBeHidden();
  await expect(toggle).toHaveAttribute('aria-expanded', 'false');
  expect(await stream.evaluate(el => {
    const r = el.getBoundingClientRect();
    return { x: r.x, y: r.y, width: r.width, height: r.height };
  })).toEqual(streamBefore);

  // Escape and the explicit close button are also supported dismissal paths.
  await toggle.click();
  await expect(overlay).toBeVisible();
  await page.keyboard.press('Escape');
  await expect(overlay).toBeHidden();

  await toggle.click();
  await expect(overlay).toBeVisible();
  await overlay.locator('.smart-chat-composer-close').click();
  await expect(overlay).toBeHidden();
  await expect(toggle).toHaveAttribute('aria-expanded', 'false');
});

