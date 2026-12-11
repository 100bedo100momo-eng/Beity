import webpush from 'npm:web-push'
import { createClient } from 'npm:@supabase/supabase-js@2'

type Webhook = { record: { recipient_id: string; entry_id?: string | null; kind: string; payload?: Record<string, unknown>; occurred_at?: string } }

const supabase = createClient(
  Deno.env.get('SUPABASE_URL')!,
  Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!
)
webpush.setVapidDetails(
  Deno.env.get('VAPID_SUBJECT')!,
  Deno.env.get('VAPID_PUBLIC_KEY')!,
  Deno.env.get('VAPID_PRIVATE_KEY')!
)

const cairoTime = (iso: string) => new Intl.DateTimeFormat('ar-EG', { timeZone: 'Africa/Cairo', hour: 'numeric', minute: '2-digit' }).format(new Date(iso))
const pounds = (minor: number) => new Intl.NumberFormat('ar-EG', { maximumFractionDigits: 0 }).format(Math.trunc(minor / 100))

Deno.serve(async (request) => {
  if (request.method !== 'POST') return new Response('method not allowed', { status: 405 })
  try {
    const body = await request.json() as Webhook
    const record = body.record
    if (!record?.recipient_id) return Response.json({ ok: true, skipped: true })
    const [{ data: subscriptions, error: subscriptionError }, { data: profile }, { data: category }] = await Promise.all([
      supabase.from('push_subscriptions').select('id,endpoint,p256dh,auth').eq('user_id', record.recipient_id),
      supabase.from('profiles').select('hide_amounts_in_push').eq('id', record.recipient_id).maybeSingle(),
      record.payload?.category_id ? supabase.from('categories').select('name_ar').eq('id', record.payload.category_id).maybeSingle() : Promise.resolve({ data: null })
    ])
    if (subscriptionError) throw subscriptionError
    const payload = record.payload ?? {}
    const author = String(payload.author_name ?? 'شريكك')
    const categoryName = String(category?.name_ar ?? 'البيت')
    const amount = Number(payload.amount_minor ?? 0)
    const bodyText = record.kind === 'comment'
      ? `${author} كتب تعليق على عملية في بيتنا`
      : profile?.hide_amounts_in_push
        ? `${author} سجّل حركة جديدة · ${categoryName} · ${cairoTime(record.occurred_at ?? new Date().toISOString())}`
        : `${author} صرف ${pounds(amount)} جنيه على: ${categoryName} · ${cairoTime(record.occurred_at ?? new Date().toISOString())}`
    const notification = JSON.stringify({ title: 'بيتنا', body: bodyText, url: record.entry_id ? `/feed?entry=${record.entry_id}` : '/notifications' })
    let sent = 0
    for (const subscription of subscriptions ?? []) {
      try {
        await webpush.sendNotification({ endpoint: subscription.endpoint, keys: { p256dh: subscription.p256dh, auth: subscription.auth } }, notification)
        sent++
      } catch (error) {
        const status = (error as { statusCode?: number }).statusCode
        if (status === 404 || status === 410) await supabase.from('push_subscriptions').delete().eq('id', subscription.id)
      }
    }
    return Response.json({ ok: true, sent })
  } catch (error) {
    console.error(error)
    return Response.json({ ok: false, error: 'temporary_failure' }, { status: 500 })
  }
})
