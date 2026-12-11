import { useEffect, useRef, useState } from 'react'
import { Link, useNavigate } from 'react-router-dom'
import { useAppStore } from './store/appStore'
import { Icon } from './ui/icons'
import { Avatar, BaytnaMark } from './ui/painters/Brand'
import { calculateBalance, calculateDues } from './core/ledger'
import { hashPin } from './core/lock'
import { formatMinor } from './core/money'
import { currentHouseholdId, currentUserId, db, enqueue, saveEntryLocally } from './data/local/db'
import { signOutEverywhere } from './data/remote/supabase'
import { newId } from './core/ids'
import { monthKey, tzOffsetMinutes } from './core/time'
import { type AttachmentRecord, type LedgerEntry, type Profile } from './types'
import { Empty, Heading, type Data } from './PagesFund'

export function Settle({ data, show }: { data: Data; show: (message: string) => void }) {
  const dues = calculateDues(data.entries, data.members.map((item) => item.user_id))
  const balance = calculateBalance(data.entries)
  const settle = async (userId: string, amount: number) => {
    if (!window.confirm(`نسجّل تسوية ${formatMinor(amount)} جنيه؟`)) return
    const now = new Date().toISOString()
    const entry: LedgerEntry = { id: newId(), household_id: await currentHouseholdId(), author_id: await currentUserId(), type: 'settlement', amount_minor: amount, category_id: null, note: 'تسوية مستحقات', payer_source: 'fund', is_exceptional: false, is_important: false, occurred_at: now, created_at_device: now, tz_offset_minutes: tzOffsetMinutes(), server_received_at: null, clock_skew_flag: false, duplicate_flag: false, settled_user_id: userId, sync_state: 'pending' }
    await saveEntryLocally(entry)
    show('اتسددت المستحقات')
  }
  return <><Heading title="كشف الحساب" subtitle="اللي دفع من جيبه، حقه محفوظ للقرش." /><div className="paper-card card-pad" style={{ marginBottom: 13 }}><span className="eyebrow">رصيد الخزينة المتاح</span><strong style={{ display: 'block', fontSize: 28, direction: 'ltr', marginTop: 5 }} className={balance.fundBalanceMinor < 0 ? 'danger' : ''}>{formatMinor(balance.fundBalanceMinor)} <small style={{ fontSize: 11 }}>جنيه</small></strong></div><div className="list">{dues.map((due) => <div className="paper-card card-pad" key={due.userId}><div className="person-line"><Avatar avatar={data.profiles.find((p) => p.id === due.userId)?.avatar_key} size="md" slot={data.members.find((member) => member.user_id === due.userId)?.color_slot ?? 1} /><div style={{ flex: 1 }}><strong>{data.profiles.find((p) => p.id === due.userId)?.display_name ?? 'عضو البيت'}</strong><span>{due.dueMinor > 0 ? 'دفع من جيبه' : 'مفيش مستحقات حالية'}</span></div><strong className={due.dueMinor > 0 ? 'honey' : 'success'} style={{ direction: 'ltr' }}>{formatMinor(Math.max(0, due.dueMinor))} ج</strong></div>{due.dueMinor > 0 && <button className="primary-button full-button" style={{ marginTop: 13 }} onClick={() => void settle(due.userId, due.dueMinor)}><Icon name="check" size={17} /> سدّد المستحق</button>}</div>)}</div><div className="paper-card card-pad" style={{ marginTop: 14 }}><strong>الحساب بينكم مش خناقة</strong><p style={{ color: 'var(--muted)', fontSize: 11 }}>الخزينة بتفتكر مين دفع، والتسوية مجرد ترتيب عادل.</p></div></>
}

export function Notifications({ data }: { data: Data }) {
  const markRead = async (id: string) => {
    const at = new Date().toISOString()
    await db.notifications.update(id, { read_at: at })
    await enqueue({ table: 'notifications', operation: 'update', payload: { id, read_at: at }, dedupe_key: `notification:${id}` })
  }
  const markAll = async () => {
    const at = new Date().toISOString()
    const unread = data.notifications.filter((item) => !item.read_at)
    for (const item of unread) {
      await db.notifications.update(item.id, { read_at: at })
      await enqueue({ table: 'notifications', operation: 'update', payload: { id: item.id, read_at: at }, dedupe_key: `notification:${item.id}` })
    }
  }
  return <><Heading title="الإشعارات" subtitle="البيت بيتكلم، ومفيش حاجة هتفوت." action={<button className="secondary-button" onClick={() => void markAll()}>علّم الكل مقروء</button>} />{data.notifications.length ? <div className="list">{data.notifications.map((item) => <button className="entry-row" key={item.id} onClick={() => { void markRead(item.id); if (item.entry_id) window.location.href = `/feed?entry=${item.entry_id}` }} style={{ textAlign: 'start', opacity: item.read_at ? .65 : 1 }}><span className="entry-icon"><Icon name={item.kind.includes('bill') ? 'bill' : item.kind === 'comment' ? 'comment' : 'bell'} size={20} /></span><span className="entry-middle"><strong>{item.kind === 'entry_created' ? `${String(item.payload.author_name ?? 'شريكك')} سجّل حركة جديدة` : item.kind === 'comment' ? 'فيه تعليق جديد' : item.kind === 'join_request' ? 'فيه طلب ربط جديد' : item.kind === 'unlink_requested' ? 'فيه طلب فك ارتباط' : 'فيه جديد في بيتنا'}</strong><span>{new Date(item.occurred_at).toLocaleString('ar-EG')}</span></span>{!item.read_at && <span className="tag">جديد</span>}</button>)}</div> : <div className="paper-card"><Empty icon="bell" title="البيت هادي" text="أي حركة أو رد من شريكك هيظهر هنا." /></div>}<div className="paper-card card-pad" style={{ marginTop: 14 }}><strong style={{ fontSize: 12 }}>الإشعارات بتوصل لما النت يرجع</strong><p style={{ color: 'var(--muted)', fontSize: 10 }}>واللي فاتك أوفلاين هتلاقيه جوه التطبيق كمان.</p></div></>
}

export function Review({ data, show }: { data: Data; show: (message: string) => void }) {
  const items = data.outbox.filter((item) => item.status === 'needs_review')
  const retry = async (id: string) => { await db.outbox.update(id, { status: 'pending', attempts: 0, error: null, next_attempt_at: null }); show('رجّعنا العملية لطابور الإرسال') }
  return <><Heading title="محتاج مراجعة" subtitle="حاجات السيرفر طلب يبصّ عليها، مش هنكررها لوحدنا." />{items.length ? <div className="list">{items.map((item) => <div className="paper-card card-pad" key={item.id}><div className="person-line"><span className="setting-icon" style={{ color: 'var(--tomato)' }}><Icon name="warning" size={18} /></span><div><strong>{item.error?.includes('تعارض') ? 'تعديل اختلف مع الموبايل التاني' : 'عملية محتاجة مراجعة'}</strong><span>{item.error || 'تحقق إضافي مطلوب'} · {item.attempts} محاولات</span></div></div><button className="secondary-button" style={{ marginTop: 12 }} onClick={() => void retry(item.id)}>جرّب تاني</button></div>)}</div> : <div className="paper-card"><Empty icon="check" title="مفيش حاجة معلّقة" text="كل عملياتكم يا إما متزامنة يا إما مستنية الشبكة بهدوء." /></div>}</>
}

function base64(value: string) { const padding = '='.repeat((4 - value.length % 4) % 4); const raw = atob((value + padding).replace(/-/g, '+').replace(/_/g, '/')); return Uint8Array.from([...raw].map((char) => char.charCodeAt(0))) }
function b64(value: ArrayBuffer | null) { return value ? btoa(String.fromCharCode(...new Uint8Array(value))) : '' }
function download(name: string, content: string, type: string) { const blob = new Blob([content], { type }); const url = URL.createObjectURL(blob); const anchor = document.createElement('a'); anchor.href = url; anchor.download = name; anchor.click(); URL.revokeObjectURL(url) }
async function blobData(blob: Blob): Promise<string> { return new Promise((resolve, reject) => { const reader = new FileReader(); reader.onload = () => resolve(String(reader.result)); reader.onerror = () => reject(reader.error); reader.readAsDataURL(blob) }) }

export function Settings({ data, show }: { data: Data; show: (message: string) => void }) {
  const navigate = useNavigate()
  const { theme, digits, setTheme, setDigits, installPrompt, hasSeenInstallGuide, markInstallGuide } = useAppStore()
  const profile = data.profiles.find((item) => item.id === data.userId) ?? data.profiles[0]
  const other = data.profiles.find((item) => item.id !== profile?.id)
  const [pinEnabled, setPinEnabled] = useState(false)
  const [editing, setEditing] = useState(false)
  const restoreRef = useRef<HTMLInputElement>(null)
  useEffect(() => { void db.meta.get('app-pin-hash').then((item) => setPinEnabled(Boolean(item?.value))) }, [])

  const saveProfile = async (name: string, avatar: string) => {
    if (!profile || !name.trim()) return
    const next = { ...profile, display_name: name.trim().slice(0, 40), avatar_key: avatar, updated_at: new Date().toISOString() }
    await db.profiles.put(next)
    await enqueue({ table: 'profiles', operation: 'upsert', payload: { id: next.id, display_name: next.display_name, avatar_key: next.avatar_key }, dedupe_key: `profile:${next.id}` })
    setEditing(false)
    show('الاسم والصورة اتغيروا عندكم الاتنين')
  }
  const lock = async () => {
    const value = window.prompt('اختار PIN من ٦ أرقام')
    if (!value || !/^\d{6}$/.test(value)) { show('الـ PIN لازم يكون ٦ أرقام'); return }
    await db.meta.put({ key: 'app-pin-hash', value: await hashPin(value) })
    setPinEnabled(true)
    show('اتقفل التطبيق بعد دقيقة في الخلفية')
  }
  const disableLock = async () => { await db.meta.delete('app-pin-hash'); setPinEnabled(false); show('قفل الـ PIN اتقفل') }
  const backup = async () => {
    const [entries, bills, templates, budgets, goals, categories, comments, attachments, outbox, meta] = await Promise.all([db.ledger.toArray(), db.bills.toArray(), db.billTemplates.toArray(), db.budgets.toArray(), db.goals.toArray(), db.categories.toArray(), db.comments.toArray(), db.attachments.toArray(), db.outbox.toArray(), db.meta.toArray()])
    const attachmentData = await Promise.all(attachments.map(async (item) => ({ ...item, blob: await blobData(item.blob) })))
    const payload = { exported_at: new Date().toISOString(), format: 'baytna-backup-v2', entries, bills, templates, budgets, goals, categories, comments, attachments: attachmentData, outbox, meta: meta.filter((item) => item.key !== 'auth-session') }
    download(`baytna-backup-${monthKey()}.json`, JSON.stringify(payload), 'application/json')
    show('نسخة البيت الكاملة نزلت على جهازك')
  }
  const restore = async (file: File) => {
    try {
      const backupData = JSON.parse(await file.text()) as { format?: string; entries?: LedgerEntry[]; bills?: Data['bills']; templates?: Data['templates']; budgets?: Data['budgets']; goals?: Data['goals']; categories?: Data['categories']; comments?: Data['comments']; attachments?: Array<Omit<AttachmentRecord, 'blob'> & { blob: string }>; outbox?: Data['outbox'] }
      if (!backupData.format?.startsWith('baytna-backup-')) throw new Error('نسخة مش بتاعة بيتنا')
      await db.transaction('rw', [db.ledger, db.bills, db.billTemplates, db.budgets, db.goals, db.categories, db.comments, db.attachments, db.outbox], async () => {
        if (backupData.entries) await db.ledger.bulkPut(backupData.entries)
        if (backupData.bills) await db.bills.bulkPut(backupData.bills)
        if (backupData.templates) await db.billTemplates.bulkPut(backupData.templates)
        if (backupData.budgets) await db.budgets.bulkPut(backupData.budgets)
        if (backupData.goals) await db.goals.bulkPut(backupData.goals)
        if (backupData.categories) await db.categories.bulkPut(backupData.categories)
        if (backupData.comments) await db.comments.bulkPut(backupData.comments)
        if (backupData.attachments) for (const item of backupData.attachments) { const response = await fetch(item.blob); await db.attachments.put({ ...item, blob: await response.blob() }) }
        if (backupData.outbox) await db.outbox.bulkPut(backupData.outbox)
      })
      show('رجّعنا نسخة البيت على الجهاز')
    } catch { show('الملف مش نسخة صالحة لبيتنا') }
  }
  const push = async () => {
    if (!('Notification' in window)) { show('المتصفح ده مش بيدعم الإشعارات'); return }
    const permission = await Notification.requestPermission()
    if (permission !== 'granted') { show('الإشعارات فضلت مقفولة، ولا يهمك'); return }
    const key = import.meta.env.VITE_VAPID_PUBLIC_KEY as string | undefined
    if (!key) { show('ضيف VITE_VAPID_PUBLIC_KEY عشان نفعل الإشعارات'); return }
    try { const registration = await navigator.serviceWorker.ready; const subscription = await registration.pushManager.subscribe({ userVisibleOnly: true, applicationServerKey: base64(key) }); await enqueue({ table: 'push_subscriptions', operation: 'upsert', payload: { user_id: await currentUserId(), endpoint: subscription.endpoint, p256dh: b64(subscription.getKey('p256dh')), auth: b64(subscription.getKey('auth')), user_agent: navigator.userAgent } }); show('الإشعارات اتفعلت على الجهاز') } catch { show('الجهاز ده مش جاهز للإشعارات دلوقتي') }
  }
  const logout = async () => { if (!window.confirm('نخرج من الحساب؟ البيانات المحلية والدفتر هيفضلوا محفوظين.')) return; await signOutEverywhere(); navigate('/welcome') }
  return <><Heading title="إعدادات بيتنا" subtitle="خلّوا التطبيق شبه بيتكم بالظبط." /><div className="paper-card profile-card"><Avatar avatar={profile?.avatar_key} size="lg" slot={1} /><div className="profile-text"><h2>{profile?.display_name ?? 'صاحب البيت'}</h2><p>بياناتك محفوظة محليًا وبتتزامن بأمان.</p><div className="color-legend" style={{ marginTop: 9 }}><span><i className="color-one" />{profile?.display_name ?? 'إنت'}</span>{other && <span><i className="color-two" />{other.display_name}</span>}</div></div><button className="icon-button" aria-label="تعديل الملف" onClick={() => setEditing(true)}><Icon name="edit" size={18} /></button></div><div className="section-heading"><h2>المظهر والأرقام</h2></div><div className="settings-list"><div className="settings-item"><span className="setting-icon"><Icon name="sun" /></span><div><strong>المظهر</strong><span>فاتح، داكن، أو زي النظام</span></div><select value={theme} onChange={(event) => setTheme(event.target.value as 'light' | 'dark' | 'system')}><option value="system">النظام</option><option value="light">فاتح</option><option value="dark">داكن</option></select></div><div className="settings-item"><span className="setting-icon"><Icon name="tune" /></span><div><strong>شكل الأرقام</strong><span>المبالغ تبقى سهلة القراءة</span></div><select value={digits} onChange={(event) => setDigits(event.target.value as 'latin' | 'arabic')}><option value="latin">1 2 3</option><option value="arabic">١ ٢ ٣</option></select></div></div><div className="section-heading"><h2>الأمان والنسخة الاحتياطية</h2></div><div className="settings-list"><button className="settings-item" onClick={() => void (pinEnabled ? disableLock() : lock())}><span className="setting-icon"><Icon name="lock" /></span><div><strong>{pinEnabled ? 'إيقاف قفل PIN' : 'قفل التطبيق بـ PIN'}</strong><span>{pinEnabled ? 'مفعل · ٦ أرقام' : 'يقفل بعد دقيقة في الخلفية'}</span></div><Icon name="chevronLeft" size={17} /></button><button className="settings-item" onClick={() => void backup()}><span className="setting-icon"><Icon name="download" /></span><div><strong>نسخة احتياطية كاملة</strong><span>الدفتر والصور والإعدادات المحلية</span></div><Icon name="chevronLeft" size={17} /></button><button className="settings-item" onClick={() => restoreRef.current?.click()}><span className="setting-icon"><Icon name="upload" /></span><div><strong>استرجاع نسخة</strong><span>استرجع ملف بيتنا من جهازك</span></div><Icon name="chevronLeft" size={17} /></button><button className="settings-item" onClick={() => void push()}><span className="setting-icon"><Icon name="bell" /></span><div><strong>إشعارات الموبايل</strong><span>بتوصل لما النت يكون موجود</span></div><Icon name="chevronLeft" size={17} /></button></div><input ref={restoreRef} type="file" accept="application/json" hidden onChange={(event) => { const file = event.target.files?.[0]; if (file) void restore(file); event.currentTarget.value = '' }} /><div className="section-heading"><h2>المزيد</h2></div><div className="settings-list"><Link className="settings-item" to="/review"><span className="setting-icon"><Icon name="warning" /></span><div><strong>عمليات محتاجة مراجعة</strong><span>{data.outbox.filter((item) => item.status === 'needs_review').length ? 'فيه حاجة مستنية عينك' : 'كله تمام'}</span></div><Icon name="chevronLeft" size={17} /></Link><Link className="settings-item" to="/pair"><span className="setting-icon"><Icon name="link" /></span><div><strong>الربط وفك الارتباط</strong><span>بيتكم الحالي · {data.members.length} أعضاء</span></div><Icon name="chevronLeft" size={17} /></Link><button className="settings-item" onClick={() => void logout()}><span className="setting-icon" style={{ color: 'var(--tomato)' }}><Icon name="unlink" /></span><div><strong>تسجيل خروج</strong><span>الخروج لا يمسح الدفتر المحلي</span></div><Icon name="chevronLeft" size={17} /></button></div><div className="paper-card card-pad" style={{ marginTop: 15, textAlign: 'center' }}><BaytnaMark size={57} /><p style={{ color: 'var(--muted)', fontSize: 10, margin: '8px 0 0' }}>بيتنا · فلوسنا في بيت واحد<br />نسخة 1.0 · معمولة بحب للبيوت المصرية</p></div>{editing && profile && <ProfileModal profile={profile} onClose={() => setEditing(false)} onSave={saveProfile} />}{!hasSeenInstallGuide && <InstallGuide onClose={markInstallGuide} prompt={installPrompt} />}</>
}

function ProfileModal({ profile, onClose, onSave }: { profile: Profile; onClose: () => void; onSave: (name: string, avatar: string) => Promise<void> }) { const [name, setName] = useState(profile.display_name); const [avatar, setAvatar] = useState(profile.avatar_key); return <div className="overlay" onClick={onClose}><div className="modal" onClick={(event) => event.stopPropagation()}><div className="modal-head"><h2>بياناتك</h2><button className="modal-close" onClick={onClose}><Icon name="close" /></button></div><div className="field"><label>الاسم الظاهر</label><input className="input" value={name} maxLength={40} onChange={(event) => setName(event.target.value)} /></div><div className="field"><label>اختار الصورة</label><div className="avatar-picker">{Array.from({ length: 8 }, (_, index) => `a${index + 1}`).map((key) => <button className={`avatar-pick ${avatar === key ? 'selected' : ''}`} key={key} onClick={() => setAvatar(key)}><Avatar avatar={key} size="sm" slot={1} /></button>)}</div></div><button className="primary-button full-button" onClick={() => void onSave(name, avatar)}>احفظ التغيير</button></div></div> }
function InstallGuide({ onClose, prompt }: { onClose: () => void; prompt: ReturnType<typeof useAppStore.getState>['installPrompt'] }) { return <div className="overlay"><div className="modal"><div className="modal-head"><h2>خلّي بيتنا جنبك</h2><button className="modal-close" onClick={onClose}><Icon name="close" /></button></div><p>بيتنا بيتثبت على الموبايل زي أي تطبيق، ويكمل شغله حتى لو النت فصل.</p>{prompt && <button className="primary-button full-button" onClick={() => { void prompt.prompt(); onClose() }}><Icon name="download" size={17} /> ثبّت بيتنا دلوقتي</button>}<div className="install-steps"><div className="install-step"><b>١</b> افتح Safari</div><div className="install-step"><b>٢</b> دوس مشاركة</div><div className="install-step"><b>٣</b> إضافة للشاشة الرئيسية</div></div><p>على iPhone، الإشعارات تشتغل بعد التثبيت من iOS 16.4 أو أحدث.</p><button className="secondary-button full-button" onClick={onClose}>تمام، بعدين</button></div></div> }
