/// <reference lib="webworker" />
import { precacheAndRoute, cleanupOutdatedCaches } from 'workbox-precaching'
import { clientsClaim } from 'workbox-core'
import { registerRoute } from 'workbox-routing'
import { NetworkFirst } from 'workbox-strategies'

declare const self: ServiceWorkerGlobalScope & { __WB_MANIFEST: Array<unknown> }

self.skipWaiting()
clientsClaim()
cleanupOutdatedCaches()
precacheAndRoute(self.__WB_MANIFEST)

registerRoute(({ request, url }) => request.mode === 'navigate' && !url.pathname.startsWith('/rest/'), new NetworkFirst({ cacheName: 'baytna-pages' }))

self.addEventListener('push', (event) => {
  const data = event.data?.json?.() ?? {}
  const title = data.title ?? 'بيتنا'
  const options: NotificationOptions = { body: data.body ?? 'عندك حاجة جديدة في بيتنا', icon: '/icon-192.svg', badge: '/favicon.svg', data: { url: data.url ?? '/' }, dir: 'rtl', lang: 'ar' }
  event.waitUntil(self.registration.showNotification(title, options))
})

self.addEventListener('notificationclick', (event) => {
  event.notification.close()
  const target = (event.notification.data?.url as string | undefined) ?? '/'
  event.waitUntil(self.clients.matchAll({ type: 'window', includeUncontrolled: true }).then((clients) => {
    const existing = clients[0]
    if (existing) { existing.navigate(target); return existing.focus() }
    return self.clients.openWindow(target)
  }))
})

self.addEventListener('sync', (event) => {
  const syncEvent = event as Event & { tag?: string; waitUntil: (promise: Promise<unknown>) => void }
  if (syncEvent.tag !== 'baytna-outbox') return
  syncEvent.waitUntil(self.clients.matchAll({ type: 'window', includeUncontrolled: true }).then((clients) => {
    clients.forEach((client) => client.postMessage({ type: 'baytna-sync' }))
  }))
})
