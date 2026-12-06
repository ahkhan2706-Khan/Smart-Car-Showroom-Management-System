/* Smart Car Showroom - browser UI (no framework, no build step).
   Data is always put into the page with textContent (never innerHTML) so database text cannot inject script. */
(function () {
  'use strict';

  /* ------------------------------------------------------------------ helpers */
  function h(tag, props, ...kids) {
    const e = document.createElement(tag);
    for (const [k, v] of Object.entries(props || {})) {
      if (v === undefined || v === null || v === false) continue;
      if (k === 'class') e.className = v;
      else if (k === 'text') e.textContent = v;
      else if (k.startsWith('on')) e.addEventListener(k.slice(2), v);
      else e.setAttribute(k, v === true ? '' : v);
    }
    for (const kid of kids.flat()) {
      if (kid === null || kid === undefined || kid === false) continue;
      e.append(kid.nodeType ? kid : document.createTextNode(String(kid)));
    }
    return e;
  }
  const $app = document.getElementById('app');
  const fmtNum = (n) => Number(n).toLocaleString('en-PK', { maximumFractionDigits: 0 });
  const MONEY = /(amount|price|revenue|cost|paid|balance|total|cash|salesin|expensesout|procurementout|refundsout|margin|due|profit|budget|allocated|spent|remaining|commission|net)/i;
  const isIdKey = (k) => /(^id$|Id$|Id[A-Z]|No$|Number$|Hours$|Days$|Minutes$|Pct$|Qty$|Quantity$|Count$|yr$|mth$)/.test(k);
  const OK = /^(Available|Delivered|Completed|Paid|Approved|Executed|Confirmed|Free|Received|Active|LoggedOut|Processed|Committed)$/;
  const WARN = /^(Pending|Partial|Reserved|InProgress|Open|Ordered|Assigned|Contacted|TestDrive|Negotiation|Booked|InTransit|Draft|High|Expired|Maintenance|Occupied|Due)$/;
  const BAD = /^(Cancelled|Rejected|Lost|Failed|Overdue|Unpaid|Hot|Urgent|RolledBack)$/;
  function pillFor(v) { const s = String(v); return OK.test(s) ? 'ok' : BAD.test(s) ? 'bad' : WARN.test(s) ? 'warn' : ''; }
  function fmtDate(s) { return String(s).replace('T', ' ').replace(/\.\d+Z?$/, '').replace(/Z$/, '').slice(0, 16).replace(/ 00:00$/, ''); }

  function toast(msg, kind) {
    const t = h('div', { class: 'toast ' + (kind || ''), text: msg });
    document.getElementById('toasts').append(t);
    setTimeout(() => t.remove(), kind === 'bad' ? 7000 : 4000);
  }

  async function api(path, opt = {}) {
    const res = await fetch(path, {
      method: opt.method || 'GET', credentials: 'same-origin',
      headers: { 'Content-Type': 'application/json', 'X-Requested-With': 'showroom' },
      body: opt.body ? JSON.stringify(opt.body) : undefined,
    });
    let data = null; try { data = await res.json(); } catch (_) { /* no body */ }
    if (!res.ok) {
      const e = new Error((data && data.error) || 'Request failed (' + res.status + ')');
      e.status = res.status; e.code = data && data.code;
      if (res.status === 401 && state.user && !opt.quiet401) { state.user = null; showAuth('Your session ended. Please sign in again.'); }
      throw e;
    }
    return data;
  }

  /* ------------------------------------------------------------------ state + lookups */
  const state = { user: null, screen: null, cache: {} };
  async function lookup(name) {
    if (state.cache[name]) return state.cache[name];
    const rows = await api(name === 'branches' ? '/api/public/branches' : '/api/public/catalog');
    state.cache[name] = rows; return rows;
  }
  const branchOpts = async () => (await lookup('branches')).map((b) => ({ v: b.branchId, l: b.branchName }));
  const variantOpts = async () => (await lookup('variants')).map((v) => ({ v: v.variantId, l: `${v.makeName} ${v.modelName} ${v.variantName}` }));

  /* ------------------------------------------------------------------ modal form */
  // fields: { n, l, t: text|number|select|datetime|date|textarea|password|email, o: options | 'branches' | 'variants', req, hidden, from, def, ph }
  async function openForm({ title, intro, fields, row, submit, onSubmit }) {
    const modal = document.getElementById('modal');
    const inputs = {};
    const body = h('form', { autocomplete: 'off' });
    for (const f of fields) {
      let val = f.from && row ? row[f.from] : f.def;
      if (f.hidden) { inputs[f.n] = { value: val }; continue; }
      let ctl;
      if (f.t === 'select') {
        let opts = f.o;
        if (opts === 'branches') opts = await branchOpts();
        if (opts === 'variants') opts = [{ v: '', l: '(any / not sure)' }, ...(await variantOpts())];
        ctl = h('select', {}, opts.map((o) => { const ov = typeof o === 'object' ? o.v : o; const ol = typeof o === 'object' ? o.l : o; return h('option', { value: ov, text: ol }); }));
        if (val !== undefined && val !== null) ctl.value = String(val);
      } else if (f.t === 'textarea') { ctl = h('textarea', { placeholder: f.ph || '' }); ctl.value = val || ''; }
      else {
        const type = { number: 'number', datetime: 'datetime-local', date: 'date', password: 'password', email: 'email' }[f.t] || 'text';
        ctl = h('input', { type, placeholder: f.ph || '', step: f.t === 'number' ? 'any' : undefined, autocomplete: f.t === 'password' ? 'new-password' : 'off' });
        if (val !== undefined && val !== null) ctl.value = String(val);
      }
      inputs[f.n] = ctl;
      body.append(h('label', { text: f.l + (f.req ? ' *' : '') }), ctl);
    }
    const msg = h('div', { class: 'err hidden' });
    const btn = h('button', { class: 'btn', type: 'submit', text: submit || 'Save' });
    const cancel = h('button', { class: 'btn ghost', type: 'button', text: 'Cancel', onclick: close });
    body.append(msg, h('div', { class: 'foot' }, cancel, btn));
    function close() { modal.classList.add('hidden'); modal.replaceChildren(); }
    body.addEventListener('submit', async (ev) => {
      ev.preventDefault();
      const payload = {};
      for (const f of fields) { const c = inputs[f.n]; const v = c.value !== undefined ? c.value : c; payload[f.n] = v === '' ? undefined : v; }
      btn.disabled = true; msg.classList.add('hidden');
      try { await onSubmit(payload); close(); }
      catch (e) { msg.textContent = e.message; msg.classList.remove('hidden'); btn.disabled = false; }
    });
    modal.replaceChildren(h('div', { class: 'dialog' }, h('h3', { text: title }), intro ? h('p', { class: 'count', text: intro }) : null, body));
    modal.classList.remove('hidden');
    const first = body.querySelector('input,select,textarea'); if (first) first.focus();
  }

  const proc = (name, body) => api('/api/proc/' + name, { method: 'POST', body });

  /* ------------------------------------------------------------------ action catalogue */
  const A = {
    walkin: { label: 'New inquiry (walk-in / phone)', proc: 'SubmitInquiry', top: true, fields: [
      { n: 'fullName', l: 'Customer name', req: 1 }, { n: 'cnic', l: 'CNIC', req: 1, ph: '12345-1234567-1' }, { n: 'phone', l: 'Phone', req: 1, ph: '0300-1234567' },
      { n: 'email', l: 'Email', t: 'email' }, { n: 'branchId', l: 'Branch', t: 'select', o: 'branches', req: 1, userBranch: 1 },
      { n: 'inquiryType', l: 'Type', t: 'select', o: ['Purchase', 'TestDrive', 'TradeIn', 'ServiceAppointment'] },
      { n: 'variantId', l: 'Interested in', t: 'select', o: 'variants' }, { n: 'source', l: 'Source', t: 'select', o: ['WalkIn', 'CallCentre'] }] },
    status: { label: 'Update status', proc: 'UpdateInquiryStatus', fields: [
      { n: 'inquiryId', hidden: 1, from: 'inquiryId' }, { n: 'newStatus', l: 'New status', t: 'select', o: ['Contacted', 'TestDrive', 'Negotiation', 'Lost'], req: 1 }] },
    testdrive: { label: 'Test drive', proc: 'ScheduleTestDrive', fields: [
      { n: 'inquiryId', hidden: 1, from: 'inquiryId' }, { n: 'vehicleId', l: 'Vehicle id (see "Available cars")', t: 'number', req: 1 }, { n: 'scheduledAt', l: 'When', t: 'datetime', req: 1 }] },
    book: { label: 'Book car', proc: 'BookVehicle', fields: [
      { n: 'inquiryId', hidden: 1, from: 'inquiryId' }, { n: 'vehicleId', l: 'Vehicle id (see "Available cars")', t: 'number', req: 1 },
      { n: 'advanceAmount', l: 'Advance payment (PKR)', t: 'number', def: 0 }, { n: 'discountAmount', l: 'Discount (PKR)', t: 'number', def: 0 },
      { n: 'approvalId', l: 'Approval id (needed above your discount limit)', t: 'number' }] },
    deliver: { label: 'Deliver', proc: 'DeliverVehicle', fields: [{ n: 'bookingId', hidden: 1, from: 'bookingId' }, { n: 'handoverNotes', l: 'Hand-over notes', t: 'textarea' }] },
    cancel: { label: 'Cancel', proc: 'CancelBooking', confirm: 'Cancel this booking? The car becomes available again.', fields: [{ n: 'bookingId', hidden: 1, from: 'bookingId' }] },
    reqApproval: { label: 'Request approval', proc: 'RequestApproval', top: true, fields: [
      { n: 'requestType', l: 'Type', t: 'select', o: ['Discount', 'Transfer', 'Refund', 'Procurement'], req: 1 }, { n: 'amount', l: 'Amount (PKR)', t: 'number' }, { n: 'remarks', l: 'Reason', t: 'textarea' }] },
    decide: { label: 'Decide', proc: 'DecideApproval', fields: [
      { n: 'approvalId', hidden: 1, from: 'approvalId' }, { n: 'decision', l: 'Decision', t: 'select', o: ['Approved', 'Rejected'], req: 1 }, { n: 'comments', l: 'Comment', t: 'textarea' }] },
    assign: { label: 'Assign', proc: 'AssignConsultant', fields: [
      { n: 'inquiryId', hidden: 1, from: 'inquiryId' }, { n: 'consultantId', l: 'Consultant id', t: 'number', req: 1 }] },
    autoassign: { label: 'Auto-assign new leads', proc: 'AutoAssignLeads', top: true, confirm: 'Assign all unassigned leads to the best free consultant?', fields: [] },
    openjob: { label: 'Open service job', proc: 'OpenServiceJob', top: true, fields: [
      { n: 'vehicleId', l: 'Vehicle id (a car we delivered)', t: 'number', req: 1 }, { n: 'jobType', l: 'Job type', t: 'select', o: ['Regular', 'Warranty', 'Repair'], req: 1 },
      { n: 'dueAt', l: 'Due', t: 'datetime', req: 1 }, { n: 'priority', l: 'Priority', t: 'select', o: ['Normal', 'High', 'Urgent'] }] },
    startjob: { label: 'Start', proc: 'StartServiceJob', fields: [{ n: 'jobId', hidden: 1, from: 'jobId' }] },
    donejob: { label: 'Complete', proc: 'CompleteServiceJob', fields: [{ n: 'jobId', hidden: 1, from: 'jobId' }] },
    issue: { label: 'Issue part', proc: 'IssuePartToJob', fields: [{ n: 'jobId', hidden: 1, from: 'jobId' }, { n: 'itemId', l: 'Part item id (1-20)', t: 'number', req: 1 }, { n: 'quantity', l: 'Quantity', t: 'number', req: 1, def: 1 }] },
    consume: { label: 'Use part', proc: 'ConsumePart', fields: [{ n: 'jobId', hidden: 1, from: 'jobId' }, { n: 'itemId', l: 'Part item id', t: 'number', req: 1 }, { n: 'quantity', l: 'Quantity used', t: 'number', req: 1, def: 1 }] },
    escalate: { label: 'Escalate overdue jobs', proc: 'EscalateOverdueJobs', top: true, confirm: 'Escalate every overdue job to the administrator?', fields: [] },
    expense: { label: 'Record expense', proc: 'RecordExpense', top: true, fields: [
      { n: 'branchId', l: 'Branch', t: 'select', o: 'branches', req: 1, userBranch: 1 }, { n: 'category', l: 'Category', t: 'select', o: ['Transport', 'Commission', 'Workshop', 'Other', 'Procurement'], req: 1 },
      { n: 'amount', l: 'Amount (PKR)', t: 'number', req: 1 }, { n: 'expenseDate', l: 'Date', t: 'date', req: 1, today: 1 }, { n: 'description', l: 'Description' }] },
    vtransfer: { label: 'Request transfer', proc: 'RequestVehicleTransfer', fields: [
      { n: 'vehicleId', hidden: 1, from: 'vehicleId' }, { n: 'toBranchId', l: 'To branch', t: 'select', o: 'branches', req: 1 }, { n: 'remarks', l: 'Remarks' }] },
    stransfer: { label: 'Request transfer', proc: 'RequestStockTransfer', fields: [
      { n: 'itemId', hidden: 1, from: 'itemId' }, { n: 'fromBranchId', hidden: 1, from: 'branchId' }, { n: 'toBranchId', l: 'To branch', t: 'select', o: 'branches', req: 1 },
      { n: 'quantity', l: 'Quantity', t: 'number', req: 1 }, { n: 'remarks', l: 'Remarks' }] },
    advVT: { label: 'Advance', proc: 'AdvanceVehicleTransfer', when: (r) => r.transferKind === 'Vehicle', fields: [
      { n: 'transferId', hidden: 1, from: 'transferId' }, { n: 'newStatus', l: 'New status', t: 'select', o: ['Approved', 'InTransit', 'Completed', 'Rejected'], req: 1 }] },
    advST: { label: 'Advance', proc: 'AdvanceStockTransfer', when: (r) => r.transferKind !== 'Vehicle', fields: [
      { n: 'transferId', hidden: 1, from: 'transferId' }, { n: 'newStatus', l: 'New status', t: 'select', o: ['Approved', 'InTransit', 'Completed', 'Rejected'], req: 1 }] },
    newPO: { label: 'New procurement order', proc: 'CreateProcurementOrder', top: true, fields: [
      { n: 'branchId', l: 'Branch', t: 'select', o: 'branches', req: 1, userBranch: 1 }, { n: 'supplierId', l: 'Supplier id (1-2 vehicles, 3-4 parts, 5-6 accessories)', t: 'number', req: 1 },
      { n: 'orderType', l: 'Order type', t: 'select', o: ['Vehicle', 'Parts', 'Accessory'], req: 1 },
      { n: 'itemsJson', l: 'Items (JSON)', t: 'textarea', req: 1, def: '[{"itemId":1,"quantity":20,"unitCost":1900}]' }] },
    poStatus: { label: 'Set order status', proc: 'SetProcurementStatus', top: true, fields: [
      { n: 'orderId', l: 'Order id', t: 'number', req: 1 }, { n: 'newStatus', l: 'New status', t: 'select', o: ['Pending', 'Ordered', 'Received', 'Cancelled'], req: 1 }] },
    pay: { label: 'Record payment', proc: 'RecordPayment', fields: [
      { n: 'invoiceId', hidden: 1, from: 'invoiceId' }, { n: 'paymentType', l: 'Method', t: 'select', o: ['Cash', 'BankLease', 'Installment'], req: 1 },
      { n: 'amount', l: 'Amount (PKR)', t: 'number', req: 1, from: 'balanceDue' }] },
    saleInv: { label: 'Create sale invoice', proc: 'CreateSaleInvoice', top: true, fields: [{ n: 'bookingId', l: 'Booking id', t: 'number', req: 1 }] },
    svcInv: { label: 'Create service invoice', proc: 'CreateServiceInvoice', top: true, fields: [{ n: 'jobId', l: 'Completed job id', t: 'number', req: 1 }, { n: 'labourCharge', l: 'Labour charge (PKR)', t: 'number', req: 1 }] },
    refund: { label: 'Request refund', proc: 'RequestRefund', top: true, fields: [
      { n: 'paymentId', l: 'Payment id', t: 'number', req: 1 }, { n: 'amount', l: 'Amount (PKR)', t: 'number', req: 1 }, { n: 'reason', l: 'Reason', req: 1 }] },
    procRefund: { label: 'Process refund', proc: 'ProcessRefund', top: true, fields: [{ n: 'refundId', l: 'Approved refund id', t: 'number', req: 1 }] },
    register: { label: 'Register user', proc: 'RegisterUser', top: true, fields: [
      { n: 'fullName', l: 'Full name', req: 1 }, { n: 'username', l: 'Username', req: 1 }, { n: 'email', l: 'Email', t: 'email', req: 1 },
      { n: 'password', l: 'Initial password (8+ chars, letters and digits)', t: 'password', req: 1 },
      { n: 'roleId', l: 'Role', t: 'select', o: 'roles', req: 1 }, { n: 'branchId', l: 'Branch', t: 'select', o: 'branches', req: 1 }] },
  };

  async function runAction(a, row, after) {
    const fields = a.fields.map((f) => ({ ...f }));
    // dynamic defaults / options
    for (const f of fields) {
      if (f.userBranch && state.user) f.def = state.user.branchId;
      if (f.today) f.def = new Date().toISOString().slice(0, 10);
      if (f.o === 'roles') { const l = await api('/api/admin/lookups'); f.o = l.roles.map((r) => ({ v: r.roleId, l: r.roleName })); }
    }
    const send = async (payload) => {
      const r = await proc(a.proc, payload);
      const out = r.result && Object.keys(r.result).length ? ' → ' + Object.entries(r.result).filter(([, v]) => v !== null).map(([k, v]) => `${k}: ${v}`).join(', ') : '';
      toast(a.label + ' done' + out, 'ok');
      if (after) after();
    };
    if (!fields.length || fields.every((f) => f.hidden)) {
      if (a.confirm && !window.confirm(a.confirm)) return;
      const payload = {}; for (const f of fields) payload[f.n] = f.from && row ? row[f.from] : f.def;
      try { await send(payload); } catch (e) { toast(e.message, 'bad'); }
      return;
    }
    await openForm({ title: a.label, fields, row, submit: 'Submit', onSubmit: send });
  }

  /* ------------------------------------------------------------------ screens per role */
  const REPORTS_ALL = [
    ['rpt/vw_SalesByBranchModel', 'Sales by branch / model / month'], ['rpt/vw_InventoryUtilization', 'Inventory utilization'],
    ['rpt/vw_StockAgeingSummary', 'Stock ageing summary'], ['rpt/vw_LeadResponse', 'Lead response time (per lead)'],
    ['rpt/vw_LeadResponseByBranch', 'Lead response time by branch'], ['rpt/vw_DeliveryTime', 'Delivery time (per car)'],
    ['rpt/vw_DeliveryTimeSummary', 'Delivery time by model'], ['rpt/vw_FinancialSummary', 'Financial summary (monthly)'],
    ['rpt/vw_ApprovalWorkflow', 'Approval workflow'], ['rpt/vw_ConsultantPerformance', 'Consultant performance'],
  ];
  const SCREENS = {
    'Administrator': [
      { id: 'dash', title: 'Dashboard', type: 'dash' },
      { id: 'leads', title: 'All leads', view: 'sales/vw_MyLeads', hide: ['priorityRank'], rowActions: ['assign'], top: ['autoassign', 'walkin'] },
      { id: 'bookings', title: 'Bookings', view: 'sales/vw_MyBookings', rowActions: ['deliver', 'cancel'] },
      { id: 'inbox', title: 'Approvals inbox', view: 'shared/vw_MyApprovalInbox', rowActions: ['decide'] },
      { id: 'reports', title: 'Reports', type: 'reports', reports: REPORTS_ALL },
      { id: 'audit', title: 'Audit trail', view: 'rpt/vw_AuditTrail', hide: ['oldValue', 'newValue'] },
      { id: 'users', title: 'Users', type: 'users', top: ['register'] },
      { id: 'sessions', title: 'Login sessions', type: 'sessions' },
      { id: 'branches', title: 'Branches', view: 'shared/vw_Branches' },
    ],
    'Sales Consultant': [
      { id: 'dash', title: 'Dashboard', type: 'dash' },
      { id: 'leads', title: 'My leads', view: 'sales/vw_MyLeads', hide: ['priorityRank', 'assignedConsultantId'], rowActions: ['status', 'testdrive', 'book'], top: ['walkin'] },
      { id: 'cars', title: 'Available cars', view: 'sales/vw_AvailableVehicles' },
      { id: 'bookings', title: 'My bookings', view: 'sales/vw_MyBookings', rowActions: ['deliver', 'cancel'] },
      { id: 'perf', title: 'My performance', view: 'sales/vw_MyPerformance' },
      { id: 'req', title: 'My requests', view: 'shared/vw_MyRequests', top: ['reqApproval'] },
      { id: 'reports', title: 'Reports', type: 'reports', reports: REPORTS_ALL.slice(0, 2) },
    ],
    'Workshop Manager': [
      { id: 'dash', title: 'Dashboard', type: 'dash' },
      { id: 'bays', title: 'Bay status', view: 'workshop/vw_BayStatus' },
      { id: 'jobs', title: 'Open jobs', view: 'workshop/vw_OpenJobs', rowActions: ['startjob', 'donejob', 'issue', 'consume'], top: ['openjob', 'escalate', 'expense'] },
      { id: 'parts', title: 'Parts used', view: 'workshop/vw_JobPartsUsage' },
      { id: 'load', title: 'Branch load', view: 'workshop/vw_BranchLoad' },
    ],
    'Inventory Manager': [
      { id: 'dash', title: 'Dashboard', type: 'dash' },
      { id: 'vstock', title: 'Vehicle stock', view: 'inventory/vw_VehicleStock', rowActions: ['vtransfer'] },
      { id: 'pstock', title: 'Parts & accessories', view: 'inventory/vw_PartsStock', rowActions: ['stransfer'], top: ['newPO', 'poStatus'] },
      { id: 'alerts', title: 'Low-stock alerts', view: 'inventory/vw_LowStockAlerts' },
      { id: 'transfers', title: 'Transfers', view: 'inventory/vw_PendingTransfers', rowActions: ['advVT', 'advST'] },
      { id: 'ageing', title: 'Stock ageing', view: 'inventory/vw_StockAgeing' },
      { id: 'inbox', title: 'Approvals inbox', view: 'shared/vw_MyApprovalInbox', rowActions: ['decide'], top: ['reqApproval'] },
      { id: 'reports', title: 'Reports', type: 'reports', reports: [REPORTS_ALL[1], REPORTS_ALL[2], REPORTS_ALL[0]] },
    ],
    'Finance Officer': [
      { id: 'dash', title: 'Dashboard', type: 'dash' },
      { id: 'invoices', title: 'Invoices', view: 'finance/vw_InvoiceBalance', rowActions: ['pay'], top: ['saleInv', 'svcInv', 'refund', 'procRefund', 'expense'] },
      { id: 'ledger', title: 'Financial ledger', view: 'finance/vw_LedgerDetail' },
      { id: 'budget', title: 'Budget vs actual', view: 'finance/vw_BudgetVsActual' },
      { id: 'profit', title: 'Vehicle profit', view: 'finance/vw_VehicleProfit' },
      { id: 'inst', title: 'Installments due', view: 'finance/vw_InstallmentsDue' },
      { id: 'inbox', title: 'Approvals inbox', view: 'shared/vw_MyApprovalInbox', rowActions: ['decide'] },
      { id: 'reports', title: 'Reports', type: 'reports', reports: REPORTS_ALL },
    ],
  };

  /* ------------------------------------------------------------------ table */
  function renderTable(rows, { hide = [], rowActions = [], onChange, name = 'export' } = {}) {
    const wrap = h('div');
    if (!rows.length) { wrap.append(h('div', { class: 'tablewrap' }, h('div', { class: 'empty', text: 'Nothing to show.' }))); return wrap; }
    const cols = Object.keys(rows[0]).filter((c) => !hide.includes(c));
    let sortKey = null, sortDir = 1, q = '';
    const search = h('input', { type: 'search', placeholder: 'Filter…', oninput: (e) => { q = e.target.value.toLowerCase(); draw(); } });
    const csvBtn = h('button', { class: 'btn ghost sm', text: 'Export CSV', onclick: exportCsv });
    const count = h('div', { class: 'count' });
    const box = h('div', { class: 'tablewrap' });
    function view() {
      let r = rows;
      if (q) r = r.filter((x) => cols.some((c) => String(x[c] ?? '').toLowerCase().includes(q)));
      if (sortKey) r = [...r].sort((a, b) => { const x = a[sortKey], y = b[sortKey]; return (x == null ? -1 : y == null ? 1 : x > y ? 1 : x < y ? -1 : 0) * sortDir; });
      return r;
    }
    function cell(k, v) {
      if (v === null || v === undefined) return h('td', { text: '—' });
      if (/^(is|has)[A-Z]/.test(k)) return h('td', {}, h('span', { class: 'pill ' + (Number(v) ? (k === 'isLow' || k === 'isOverdue' || k === 'hasOpenEscalation' ? 'bad' : 'ok') : ''), text: Number(v) ? 'Yes' : 'No' }));
      if (/(status|priority|decision)$/i.test(k) && typeof v === 'string') return h('td', {}, h('span', { class: 'pill ' + pillFor(v), text: v }));
      if (typeof v === 'string' && /^\d{4}-\d{2}-\d{2}T/.test(v)) return h('td', { text: fmtDate(v) });
      if (typeof v === 'number') return h('td', { class: 'num', text: !isIdKey(k) && (MONEY.test(k) || Math.abs(v) >= 100000) ? fmtNum(v) : Number.isInteger(v) ? String(v) : v.toFixed(2) });
      return h('td', { text: String(v), title: String(v) });
    }
    function draw() {
      const r = view();
      const head = h('tr', {}, cols.map((c) => h('th', { text: c + (sortKey === c ? (sortDir > 0 ? ' ▲' : ' ▼') : ''), onclick: () => { sortDir = sortKey === c ? -sortDir : 1; sortKey = c; draw(); } })), rowActions.length ? h('th', { text: '' }) : null);
      const body = r.slice(0, 500).map((row) => {
        const tr = h('tr', { class: Number(row.isOverdue) === 1 ? 'over' : '' }, cols.map((c) => cell(c, row[c])));
        if (rowActions.length) {
          tr.append(h('td', { class: 'act' }, rowActions.map((id) => A[id]).filter((a) => !a.when || a.when(row)).map((a) =>
            h('button', { class: 'btn ghost sm', style: 'margin-right:4px', text: a.label, onclick: () => runAction(a, row, onChange) }))));
        }
        return tr;
      });
      box.replaceChildren(h('table', {}, h('thead', {}, head), h('tbody', {}, body)));
      count.textContent = `${r.length.toLocaleString()} row${r.length === 1 ? '' : 's'}${r.length > 500 ? ' (first 500 shown)' : ''}${rows.length >= 500 ? ' · newest 500 loaded from the database' : ''}`;
    }
    function exportCsv() {
      const esc = (v) => '"' + String(v ?? '').replace(/"/g, '""') + '"';
      const text = [cols.map(esc).join(','), ...view().map((r) => cols.map((c) => esc(r[c])).join(','))].join('\n');
      const a = h('a', { href: URL.createObjectURL(new Blob([text], { type: 'text/csv' })), download: name + '.csv' }); a.click();
    }
    draw();
    wrap.append(h('div', { class: 'tools', style: 'margin-bottom:10px' }, search, csvBtn), box, count);
    return wrap;
  }

  /* ------------------------------------------------------------------ charts */
  function barChart(title, data, money) {
    const max = Math.max(1, ...data.map((d) => Number(d.v) || 0));
    return h('div', { class: 'panel' }, h('h3', { text: title }),
      data.length ? h('div', { class: 'bars' }, data.map((d) => h('div', { class: 'bar' },
        h('span', { class: 'lab', text: d.k ?? '—', title: d.k ?? '' }),
        h('span', { class: 'trk' }, h('span', { class: 'fill', style: `width:${Math.max(2, (Number(d.v) / max) * 100)}%;display:block` })),
        h('span', { class: 'num', text: fmtNum(d.v) })))) : h('div', { class: 'empty', text: 'No data yet.' }));
  }
  const agg = (v, group, sum) => api(`/api/agg/${v}?group=${group}${sum ? '&sum=' + sum : ''}`).catch(() => []);
  const total = (rows) => rows.reduce((s, r) => s + (Number(r.v) || 0), 0);
  const card = (k, v) => h('div', { class: 'card' }, h('div', { class: 'k', text: k }), h('div', { class: 'v', text: v }));

  async function renderDash(c) {
    const role = state.user.roleName;
    const cards = h('div', { class: 'cards' }); const panels = h('div', { class: 'panels' });
    c.append(cards, panels);
    if (role === 'Administrator' || role === 'Finance Officer') {
      const [byBranch, ledger, netB, inv, inbox, jobs] = await Promise.all([
        agg('rpt/vw_SalesByBranchModel', 'branchName', 'revenue'), agg('finance/vw_LedgerDetail', 'category', 'amount'),
        agg('rpt/vw_FinancialSummary', 'branchName', 'netCash'), agg('finance/vw_InvoiceBalance', 'status', 'balanceDue'),
        agg('shared/vw_MyApprovalInbox', 'requestType'), role === 'Administrator' ? agg('workshop/vw_OpenJobs', 'status') : Promise.resolve([])]);
      const unpaid = inv.filter((r) => r.k !== 'Paid').reduce((s, r) => s + Number(r.v), 0);
      cards.append(card('Booked revenue (PKR)', fmtNum(total(byBranch))), card('Net cash (PKR)', fmtNum(total(netB))), card('Unpaid balances (PKR)', fmtNum(unpaid)), card('Approvals waiting', fmtNum(total(inbox))));
      if (jobs.length) cards.append(card('Open service jobs', fmtNum(total(jobs))));
      panels.append(barChart('Booked revenue by branch (PKR)', byBranch), barChart('Money in / out by category (PKR)', ledger), barChart('Net cash by branch (PKR)', netB), barChart('Invoice balance due by status (PKR)', inv));
      if (role === 'Administrator') {
        const [stock, leads] = await Promise.all([agg('inventory/vw_VehicleStock', 'status'), agg('sales/vw_MyLeads', 'status')]);
        panels.append(barChart('Vehicles by status', stock), barChart('Inquiries by status', leads));
      }
    } else if (role === 'Sales Consultant') {
      const [perf, leads, cars] = await Promise.all([api('/api/view/sales/vw_MyPerformance'), agg('sales/vw_MyLeads', 'status'), agg('sales/vw_AvailableVehicles', 'modelName')]);
      const p = perf.rows[0] || {};
      cards.append(card('Leads handled', fmtNum(p.leadsHandled || 0)), card('Bookings', fmtNum(p.bookings || 0)), card('Delivered', fmtNum(p.delivered || 0)), card('Discount limit', (p.discountLimit ?? 0) + ' %'));
      panels.append(barChart('My leads by status', leads), barChart('Cars available in my branch, by model', cars));
    } else if (role === 'Workshop Manager') {
      const [bays, jobs, prio] = await Promise.all([api('/api/view/workshop/vw_BayStatus'), agg('workshop/vw_OpenJobs', 'status'), agg('workshop/vw_OpenJobs', 'priority')]);
      const over = bays.rows.filter((b) => Number(b.isOverdue) === 1).length;
      cards.append(card('Bays', bays.rows.length), card('Occupied', bays.rows.filter((b) => b.bayStatus === 'Occupied').length), card('Overdue jobs', over), card('Open + in progress', fmtNum(total(jobs))));
      panels.append(barChart('Jobs by status', jobs), barChart('Jobs by priority', prio),
        h('div', { class: 'panel', style: 'grid-column:1/-1' }, h('h3', { text: 'Service bays' }), h('div', { class: 'bays' }, bays.rows.map((b) =>
          h('div', { class: 'bay ' + b.bayStatus + (Number(b.isOverdue) ? ' over' : '') }, h('b', { text: 'Bay ' + b.bayNumber + ' · ' + b.bayType }), h('span', { text: b.bayStatus }),
            b.jobId ? h('div', { text: `Job ${b.jobId} · ${b.jobType}${Number(b.isOverdue) ? ' · OVERDUE' : ''}` }) : null)))));
    } else if (role === 'Inventory Manager') {
      const [stock, byBranch, alerts, tr] = await Promise.all([agg('inventory/vw_VehicleStock', 'status'), agg('inventory/vw_VehicleStock', 'branchName'),
        agg('inventory/vw_LowStockAlerts', 'alertKind'), agg('inventory/vw_PendingTransfers', 'status')]);
      cards.append(card('Vehicles in stock system', fmtNum(total(stock))), card('Low-stock alerts', fmtNum(total(alerts))), card('Transfers (all)', fmtNum(total(tr))));
      panels.append(barChart('Vehicles by status', stock), barChart('Vehicles by branch', byBranch), barChart('Transfers by status', tr), barChart('Alerts by kind', alerts));
    }
  }

  /* ------------------------------------------------------------------ app shell */
  async function showScreen(id) {
    const list = SCREENS[state.user.roleName]; const s = list.find((x) => x.id === id) || list[0];
    state.screen = s.id;
    document.querySelectorAll('.side nav button').forEach((b) => b.classList.toggle('on', b.dataset.id === s.id));
    const content = document.querySelector('.content');
    const reload = () => showScreen(s.id);
    const topBtns = (s.top || []).map((id) => A[id]).map((a) => h('button', { class: 'btn sm', text: a.label, onclick: () => runAction(a, null, reload) }));
    const head = h('div', { class: 'head' }, h('h2', { text: s.title }), h('div', { class: 'tools' }, topBtns, h('button', { class: 'btn ghost sm', text: 'Refresh', onclick: reload })));
    content.replaceChildren(head, h('div', { class: 'empty', text: 'Loading…' }));
    const body = h('div');
    try {
      if (s.type === 'dash') await renderDash(body);
      else if (s.type === 'reports') {
        const sel = h('select', { style: 'max-width:340px' }, s.reports.map(([v, l]) => h('option', { value: v, text: l })));
        const out = h('div', { style: 'margin-top:12px' });
        const load = async () => { out.replaceChildren(h('div', { class: 'empty', text: 'Loading…' })); try { const r = await api('/api/view/' + sel.value + '?limit=1000'); out.replaceChildren(renderTable(r.rows, { name: sel.value.split('/')[1] })); } catch (e) { out.replaceChildren(h('div', { class: 'err', text: e.message })); } };
        sel.addEventListener('change', load); body.append(sel, out); await load();
      } else if (s.type === 'users') { const r = await api('/api/admin/users'); body.append(renderTable(r.rows, { name: 'users' })); }
      else if (s.type === 'sessions') { const r = await api('/api/admin/sessions'); body.append(renderTable(r.rows, { name: 'login_sessions' })); }
      else { const r = await api('/api/view/' + s.view + (s.view === 'rpt/vw_AuditTrail' ? '?limit=1000' : '')); body.append(renderTable(r.rows, { hide: s.hide || [], rowActions: s.rowActions || [], onChange: reload, name: s.view.split('/')[1] })); }
    } catch (e) { body.append(h('div', { class: 'err', text: e.message })); }
    content.replaceChildren(head, body);
  }

  function showApp() {
    const u = state.user; const list = SCREENS[u.roleName];
    $app.replaceChildren(h('div', { class: 'shell' },
      h('aside', { class: 'side' }, h('div', { class: 'logo' }, h('div', { class: 'logo-mark', text: 'S' }), 'Smart Showroom'),
        h('nav', {}, list.map((s) => h('button', { 'data-id': s.id, text: s.title, onclick: () => showScreen(s.id) })))),
      h('div', { class: 'main' },
        h('div', { class: 'top' }, h('div', { class: 'who' }, h('b', { text: u.fullName }), h('span', { class: 'badge', text: u.roleName }), h('span', { class: 'count', text: u.branchName })),
          h('div', { class: 'tools' },
            h('button', { class: 'btn ghost sm', text: 'Change password', onclick: () => openForm({ title: 'Change password', fields: [
              { n: 'oldPassword', l: 'Current password', t: 'password', req: 1 }, { n: 'newPassword', l: 'New password (8+ characters, letters and digits)', t: 'password', req: 1 }],
              submit: 'Change', onSubmit: async (p) => { await proc('ChangePassword', p); toast('Password changed', 'ok'); } }) }),
            h('button', { class: 'btn dark sm', text: 'Sign out', onclick: async () => { try { await api('/api/logout', { method: 'POST', body: {} }); } catch (_) { /* ignore */ } state.user = null; showAuth(); } }))),
        h('div', { class: 'content' }))));
    showScreen('dash');
  }

  /* ------------------------------------------------------------------ login + public inquiry */
  function showAuth(message) {
    const tabLogin = h('button', { class: 'on', text: 'Staff sign in' }); const tabInq = h('button', { text: 'Customer inquiry' });
    const pane = h('div');
    const set = (which) => { tabLogin.classList.toggle('on', which === 'login'); tabInq.classList.toggle('on', which === 'inq'); pane.replaceChildren(which === 'login' ? loginForm() : inquiryForm()); };
    tabLogin.onclick = () => set('login'); tabInq.onclick = () => set('inq');

    function loginForm() {
      const user = h('input', { autocomplete: 'username', required: true }); const pass = h('input', { type: 'password', autocomplete: 'current-password', required: true });
      const err = h('div', { class: message ? 'err' : 'err hidden', text: message || '' });
      const btn = h('button', { class: 'btn', type: 'submit', style: 'width:100%;margin-top:18px', text: 'Sign in' });
      const f = h('form', {}, h('h2', { text: 'Welcome back' }), h('p', { class: 'count', text: 'Sign in with your staff account.' }),
        h('label', { text: 'Username' }), user, h('label', { text: 'Password' }), pass, err, btn,
        h('div', { class: 'demo' }, 'Demo accounts (project data): ', h('code', { text: 'admin' }), ', ', h('code', { text: 'sales1_isb' }), ', ', h('code', { text: 'workshop_isb' }), ', ', h('code', { text: 'inventory_isb' }), ', ', h('code', { text: 'finance_isb' }), ' · password ', h('code', { text: 'Showroom#2026' })));
      f.addEventListener('submit', async (e) => {
        e.preventDefault(); btn.disabled = true; err.classList.add('hidden');
        try { const r = await api('/api/login', { method: 'POST', body: { username: user.value, password: pass.value }, quiet401: true }); state.user = r.user; showApp(); }
        catch (x) { err.textContent = x.message; err.classList.remove('hidden'); btn.disabled = false; pass.value = ''; }
      });
      return f;
    }
    function inquiryForm() {
      const f = h('form', {}, h('h2', { text: 'Tell us what you are looking for' }), h('p', { class: 'count', text: 'A consultant from the branch you choose will contact you.' }));
      const ok = h('div', { class: 'okmsg hidden' }); const err = h('div', { class: 'err hidden' });
      const ctl = {};
      const add = (n, label, el, req) => { ctl[n] = el; f.append(h('label', { text: label + (req ? ' *' : '') }), el); };
      add('fullName', 'Full name', h('input', { required: true }), 1);
      f.append(h('div', { class: 'row2' }));
      add('cnic', 'CNIC', h('input', { placeholder: '12345-1234567-1', required: true, pattern: '\\d{5}-\\d{7}-\\d' }), 1);
      add('phone', 'Phone', h('input', { placeholder: '0300-1234567', required: true }), 1);
      add('email', 'Email', h('input', { type: 'email' }));
      const br = h('select', { required: true }, h('option', { value: '', text: 'Loading…' })); add('branchId', 'Nearest branch', br, 1);
      add('inquiryType', 'I want to', h('select', {}, [['Purchase', 'Buy a car'], ['TestDrive', 'Book a test drive'], ['TradeIn', 'Trade in my car'], ['ServiceAppointment', 'Book a service']].map(([v, l]) => h('option', { value: v, text: l }))));
      const va = h('select', {}, h('option', { value: '', text: '(not sure yet)' })); add('variantId', 'Car of interest', va);
      lookup('branches').then((rows) => br.replaceChildren(h('option', { value: '', text: 'Choose…' }), ...rows.map((b) => h('option', { value: b.branchId, text: `${b.branchName}` })))).catch(() => {});
      lookup('variants').then((rows) => va.append(...rows.map((v) => h('option', { value: v.variantId, text: `${v.makeName} ${v.modelName} ${v.variantName}` })))).catch(() => {});
      const btn = h('button', { class: 'btn', type: 'submit', style: 'width:100%;margin-top:18px', text: 'Send inquiry' });
      f.append(err, ok, btn);
      f.addEventListener('submit', async (e) => {
        e.preventDefault(); btn.disabled = true; err.classList.add('hidden'); ok.classList.add('hidden');
        const body = {}; for (const [k, c] of Object.entries(ctl)) body[k] = c.value === '' ? undefined : c.value;
        try { const r = await api('/api/public/inquiry', { method: 'POST', body }); ok.textContent = `Thank you! Your inquiry number is ${r.inquiryId}. We will contact you shortly.`; ok.classList.remove('hidden'); f.reset(); }
        catch (x) { err.textContent = x.message; err.classList.remove('hidden'); }
        btn.disabled = false;
      });
      return f;
    }
    $app.replaceChildren(h('div', { class: 'auth' },
      h('section', { class: 'auth-art' }, h('div', { class: 'logo' }, h('div', { class: 'logo-mark', text: 'S' }), 'Smart Car Showroom'),
        h('div', {}, h('h1', { text: 'Sales, stock, workshop and finance in one place.' }), h('p', { text: 'Every action runs inside the database as your own role, so you only see and change what your job allows.' })),
        h('ul', {}, ['Role-based access enforced by SQL Server', 'Approvals for big discounts, refunds and orders', 'Every change recorded in the audit trail'].map((t) => h('li', { text: t })))),
      h('section', { class: 'auth-panel' }, h('div', { class: 'auth-card' }, h('div', { class: 'tabs' }, tabLogin, tabInq), pane))));
    set('login');
  }

  /* ------------------------------------------------------------------ start */
  (async function init() {
    try { const r = await api('/api/me', { quiet401: true }); state.user = r.user; showApp(); }
    catch (_) { showAuth(); }
  })();
})();
