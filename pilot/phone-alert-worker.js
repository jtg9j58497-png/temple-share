const alerts = {
  share: ['A shared card was accepted.', 'activity'],
  trade: ['You have a Family Name Trade update.', 'trade'],
  chat: ['You have a new private message.', 'messages'],
  private_offer: ['A family name has been shared privately with you.', 'private-offers'],
  name_shared: ['A name was shared with you via FamilySearch.', 'service'],
  completion: ['A shared ordinance was reported complete.', 'activity'],
};

self.addEventListener('install', event => event.waitUntil(self.skipWaiting()));
self.addEventListener('activate', event => event.waitUntil(self.clients.claim()));

self.addEventListener('push', event => {
  let payload;
  try { payload = event.data?.json(); } catch { return; }
  const {kind, id} = payload || {};
  if (!Object.hasOwn(alerts, kind)) return;
  event.waitUntil(self.registration.showNotification('Temple Name Share', {
    body: alerts[kind][0],
    icon: './app-icon-192.png',
    tag: 'temple-name-share-' + kind,
    data: {kind, id},
  }));
});

self.addEventListener('notificationclick', event => {
  event.notification.close();
  const kind = event.notification.data?.kind;
  if (!Object.hasOwn(alerts, kind)) return;
  const destination = new URL('./connected-test.html', self.registration.scope);
  destination.searchParams.set('alert', alerts[kind][1]);
  const id = event.notification.data?.id;
  if (typeof id === 'string' && /^[a-f0-9-]{36}$/.test(id)) destination.searchParams.set('item', id);
  event.waitUntil(self.clients.openWindow(destination.href));
});
