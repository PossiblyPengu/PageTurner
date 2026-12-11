// Pageturner is an iPhone app now; the web version it replaced is gone.
//
// This file exists only for a browser that still has that web app installed: its old service worker
// checks here for an update, finds this, and this removes the app's caches, unregisters itself and
// reloads any open page onto the install page. It touches nothing else — a library the old web app
// kept in IndexedDB stays where it is, and can still be exported with iOS's own tools.
// Safe to delete once nobody could still have it installed.
self.addEventListener("install", () => self.skipWaiting());

self.addEventListener("activate", (event) => {
  event.waitUntil(
    (async () => {
      for (const key of await caches.keys()) await caches.delete(key);
      await self.registration.unregister();
      for (const client of await self.clients.matchAll({ type: "window" })) client.navigate(client.url);
    })()
  );
});
