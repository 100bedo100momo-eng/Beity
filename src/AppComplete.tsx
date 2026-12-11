import { useEffect, useMemo, useState, type ReactNode } from 'react'
import { Link, Navigate, Route, Routes, useLocation, useNavigate, useSearchParams } from 'react-router-dom'
import { registerSW } from 'virtual:pwa-register'
import { useBaytnaData } from './hooks/useBaytnaData'
import { useAppStore } from './store/appStore'
import { BaytnaMark, Avatar, PaperGrain } from './ui/painters/Brand'
import { Icon, type IconName } from './ui/icons'
import { activeEntries, calculateBalance, calculateDues, entriesForMonth, reportMonth, validateSplits } from './core/ledger'
import { formatMinor, formatPercent, parseMinor } from './core/money'
import { cairoDateTime, dateTimeLabel, localDateInputValue, monthKey, monthLabel, occurredAtFromDateInput, shortDate, timeLabel, tzOffsetMinutes } from './core/time'
import { currentHouseholdId, currentUserId, db, enqueue, reverseEntryLocally, saveEntryLocally } from './data/local/db'
import { verifyPin } from './core/lock'
import { newId } from './core/ids'
import { getAuthSession, hydrateLocalUser, isSupabaseConfigured, supabase } from './data/remote/supabase'
import { startSync, syncNow, subscribeSync } from './core/sync/syncService'
import { type BillInstance, type Category, type EntryType, type LedgerEntry, type Profile, type ReportSummary, type PayerSource } from './types'
import { Add, Auth, Bills, Budgets, Feed, Goals, Notifications, Onboarding, Pair, Reports, Review, Settings, Settle, Welcome } from './AppPages'

const allIcons: IconName[] = ['home','feed','bill','report','settings','plus','deposit','expense','wallet','arrowDown','arrowUp','search','filter','check','clock','bell','chevronLeft','chevronDown','copy','share','close','menu','more','calendar','note','star','flag','bolt','water','gas','internet','mobile','rent','food','groceries','transport','fuel','health','education','clothes','gifts','fun','maintenance','kids','installment','other','salary','bonus','goal','heart','lock','moon','sun','download','upload','shield','comment','undo','edit','unlink','user','eye','tune','back','spark','warning','link','receipt']
const catIcon = (icon?: string | null): IconName => allIcons.includes(icon as IconName) ? icon as IconName : 'other'
const catName = (categories: Category[], id?: string | null) => categories.find((item) => item.id === id)?.name_ar ?? 'تاني'
const profileName = (profiles: Profile[], id?: string | null) => profiles.find((item) => item.id === id)?.display_name ?? 'حد من البيت'

function useToast() { const [message, setMessage] = useState<string | null>(null); useEffect(() => { if (!message) return; const timer = window.setTimeout(() => setMessage(null), 3500); return () => window.clearTimeout(timer) }, [message]); return { message, show: setMessage } }

export default function BaytnaApp() {
  const { theme } = useAppStore()
  const [update, setUpdate] = useState<(() => Promise<void>) | null>(null)
  const [authReady, setAuthReady] = useState(!isSupabaseConfigured)
  const [authenticated, setAuthenticated] = useState(!isSupabaseConfigured)
  useEffect(() => { document.documentElement.dataset.theme = theme }, [theme])
  useEffect(() => {
    const handler = (event: Event) => { event.preventDefault(); useAppStore.getState().setInstallPrompt(event as never) }
    window.addEventListener('beforeinstallprompt', handler)
    return () => window.removeEventListener('beforeinstallprompt', handler)
  }, [])
  useEffect(() => {
    if (!supabase) return
    let active = true
    void getAuthSession().then(async (session) => {
      if (!active) return
      if (session?.user) await hydrateLocalUser(session.user)
      setAuthenticated(Boolean(session?.user))
      setAuthReady(true)
    })
    const { data } = supabase.auth.onAuthStateChange((_event, session) => {
      if (!active) return
      setAuthenticated(Boolean(session?.user))
      if (session?.user) void hydrateLocalUser(session.user)
    })
    return () => { active = false; data.subscription.unsubscribe() }
  }, [])
  useEffect(() => {
    if (!authReady || !authenticated) return
    return startSync()
  }, [authReady, authenticated])
  useEffect(() => { let updateSW: () => Promise<void>; updateSW = registerSW({ immediate: true, onNeedRefresh: () => setUpdate(() => updateSW) }); return () => undefined }, [])
  if (!authReady) return <div className="boot-splash"><BaytnaMark size={56} /><strong>بيتنا</strong><span>بنجهّز البيت</span></div>
  if (isSupabaseConfigured && !authenticated) return <Routes><Route path="/welcome" element={<Welcome />} /><Route path="/auth" element={<Auth />} /><Route path="*" element={<Navigate to="/auth" replace />} /></Routes>
  return <Routes><Route path="/welcome" element={<Welcome />} /><Route path="/auth" element={<Auth />} /><Route path="/onboarding" element={<Onboarding />} /><Route path="*" element={<Shell update={update} />} /></Routes>
}

function Shell({ update }: { update: (() => Promise<void>) | null }) {
  const data = useBaytnaData(); const { message, show } = useToast(); const [menu, setMenu] = useState(false); const [time, setTime] = useState(Date.now()); const [locked, setLocked] = useState(false); const hiddenAt = useMemo(() => ({ value: 0 }), []); const { undoEntryId, undoUntil, clearUndo } = useAppStore()
  useEffect(() => { const timer = window.setInterval(() => setTime(Date.now()), 500); return () => window.clearInterval(timer) }, [])
  useEffect(() => {
    const onVisibility = () => {
      if (document.visibilityState === 'hidden') { hiddenAt.value = Date.now(); return }
      if (!hiddenAt.value || Date.now() - hiddenAt.value < 60_000) return
      hiddenAt.value = 0
      void db.meta.get('app-pin-hash').then((record) => { if (record?.value) setLocked(true) })
    }
    document.addEventListener('visibilitychange', onVisibility)
    return () => document.removeEventListener('visibilitychange', onVisibility)
  }, [hiddenAt])
  // A local undo never deletes a ledger row. It appends a reversal, preserving the
  // same append-only invariant offline and online.
  const undo = async () => { if (!undoEntryId || !undoUntil || time > undoUntil) return; const original = await db.ledger.get(undoEntryId); if (!original) return; await reverseEntryLocally(original); clearUndo(); show('اتسجل العكس، والدفتر فضل ثابت') }
  const hasHousehold = data.members.length > 0
  if (locked) return <PinLock onUnlock={() => setLocked(false)} />
  return <div className="app-frame"><PaperGrain /><TopBar data={data} openMenu={() => setMenu(true)} /><main className="app-main"><Routes><Route path="/" element={hasHousehold ? <Home data={data} /> : <Navigate to="/pair" replace />} /><Route path="/add" element={<Add data={data} show={show} />} /><Route path="/feed" element={<Feed data={data} show={show} />} /><Route path="/bills" element={<Bills data={data} show={show} />} /><Route path="/budgets" element={<Budgets data={data} show={show} />} /><Route path="/goals" element={<Goals data={data} show={show} />} /><Route path="/reports" element={<Reports data={data} show={show} />} /><Route path="/settle" element={<Settle data={data} show={show} />} /><Route path="/notifications" element={<Notifications data={data} />} /><Route path="/review" element={<Review data={data} show={show} />} /><Route path="/settings" element={<Settings data={data} show={show} />} /><Route path="/pair" element={<Pair data={data} show={show} />} /><Route path="*" element={<Navigate to="/" replace />} /></Routes></main><BottomNav />{menu && <Menu close={() => setMenu(false)} />}{message && <div className="toast"><Icon name="check" size={18} /><span>{message}</span>{undoEntryId && undoUntil && time < undoUntil && <button className="toast-action" onClick={() => void undo()}>تراجع</button>}</div>}{update && <div className="update-banner"><Icon name="spark" size={18} /><span>فيه نسخة أحدث من بيتنا</span><button onClick={() => void update()}>حدّث بأمان</button></div>}</div>
}

function PinLock({ onUnlock }: { onUnlock: () => void }) {
  const [pin, setPin] = useState('')
  const [error, setError] = useState('')
  const submit = async () => {
    const expected = (await db.meta.get('app-pin-hash'))?.value
    if (typeof expected === 'string' && /^\d{6}$/.test(pin) && await verifyPin(pin, expected)) { setPin(''); setError(''); onUnlock(); return }
    setPin(''); setError('الـ PIN مش مظبوط، جرّب تاني')
  }
  return <div className="auth-page"><div className="auth-panel"><BaytnaMark size={70} /><div className="paper-card form-card" style={{ marginTop: 22, textAlign: 'center' }}><h1>بيتنا متقفل</h1><p>اكتب الـ PIN عشان نرجعلك حساب البيت.</p><input className="input" type="password" inputMode="numeric" maxLength={6} value={pin} onChange={(event) => setPin(event.target.value.replace(/\D/g, '').slice(0, 6))} onKeyDown={(event) => { if (event.key === 'Enter') void submit() }} autoFocus dir="ltr" />{error && <p className="tag tag-muted" style={{ color: 'var(--tomato)', marginTop: 10 }}>{error}</p>}<button className="primary-button full-button" style={{ marginTop: 14 }} disabled={pin.length !== 6} onClick={() => void submit()}><Icon name="lock" size={17} /> افتح بيتنا</button></div></div></div>
}

function TopBar({ data, openMenu }: { data: ReturnType<typeof useBaytnaData>; openMenu: () => void }) { const member = data.members.find((item) => item.user_id === data.userId); const profile = data.profiles.find((item) => item.id === data.userId) ?? data.profiles[0]; const unread = data.notifications.filter((item) => !item.read_at).length; return <header className="topbar"><Link to="/"><BaytnaMark size={47} /></Link><div className="topbar-actions"><SyncChip count={data.outbox.length} /><Link className="icon-button" to="/notifications" aria-label="الإشعارات"><Icon name="bell" size={20} />{unread > 0 && <i className="notification-dot" />}</Link><button className="icon-button" onClick={openMenu}><Avatar avatar={profile?.avatar_key} size="sm" slot={member?.color_slot ?? 1} /></button></div></header> }
function SyncChip({ count }: { count: number }) { const [status, setStatus] = useState('synced'); useEffect(() => subscribeSync((item) => setStatus(item.status)), []); const label = status === 'syncing' ? 'بيزامن' : status === 'offline' ? `بانتظار النت${count ? ` · ${count}` : ''}` : count ? 'فيه عمليات' : 'متزامن'; return <button className="sync-pill" onClick={() => void syncNow()}><i className={`sync-dot ${status}`} />{label}</button> }
function BottomNav() { const location = useLocation(); const items: Array<[string, string, IconName]> = [['/','الرئيسية','home'],['/feed','السجل','feed'],['/bills','الفواتير','bill'],['/reports','التقارير','report'],['/settings','إعدادات','settings']]; return <nav className="bottom-nav"><div className="bottom-nav-inner">{items.slice(0,2).map(([path,label,icon]) => <Link key={path} className={`nav-item ${location.pathname === path ? 'active' : ''}`} to={path}><Icon name={icon} /><span>{label}</span></Link>)}<Link className="nav-item nav-center" to="/add?type=expense"><span className="nav-plus"><Icon name="plus" size={25} /></span><span>إضافة</span></Link>{items.slice(2).map(([path,label,icon]) => <Link key={path} className={`nav-item ${location.pathname === path ? 'active' : ''}`} to={path}><Icon name={icon} /><span>{label}</span></Link>)}</div></nav> }
function Menu({ close }: { close: () => void }) { const navigate = useNavigate(); const links: Array<[string,string,IconName]> = [['/budgets','الميزانيات','tune'],['/goals','أهدافنا','goal'],['/settle','كشف الحساب','wallet'],['/notifications','الإشعارات','bell'],['/review','محتاج مراجعة','warning'],['/pair','الربط والبيت','link']]; return <div className="overlay" onClick={close}><aside className="modal" onClick={(event) => event.stopPropagation()} style={{ maxWidth: 410, marginInlineStart: 'auto', marginInlineEnd: 0, alignSelf: 'stretch', borderRadius: 25 }}><div className="modal-head"><BaytnaMark size={42} /><button className="modal-close" onClick={close}><Icon name="close" size={18} /></button></div><div className="settings-list">{links.map(([path,label,icon]) => <button className="settings-item" key={path} onClick={() => { close(); navigate(path) }}><span className="setting-icon"><Icon name={icon} /></span><div><strong>{label}</strong><span>كل تفاصيل بيتنا في مكانها</span></div><Icon name="chevronLeft" size={17} /></button>)}</div><Link className="secondary-button full-button" style={{ marginTop: 15 }} to="/settings" onClick={close}>الإعدادات</Link></aside></div> }
function Heading({ title, subtitle, action }: { title:string; subtitle?:string; action?:ReactNode }) { return <div className="page-heading"><div><h1>{title}</h1>{subtitle && <p>{subtitle}</p>}</div>{action && <div className="heading-side">{action}</div>}</div> }
function Empty({ icon, title, text }: { icon:IconName; title:string; text:string }) { return <div className="empty-state"><div className="empty-illustration"><Icon name={icon} /></div><h3>{title}</h3><p>{text}</p></div> }
function Entry({ entry, data, onClick }: { entry:LedgerEntry; data:ReturnType<typeof useBaytnaData>; onClick?:()=>void }) { const category=data.categories.find((item)=>item.id===entry.category_id); const incoming=entry.type==='deposit'||entry.type==='goal_withdrawal'; return <button className="entry-row" onClick={onClick} style={{ width:'100%', textAlign:'start', cursor:onClick?'pointer':'default' }}><span className={`entry-icon ${incoming?'deposit':'expense'}`}><Icon name={entry.type==='reversal'?'undo':catIcon(category?.icon)} size={20}/></span><span className="entry-middle"><strong>{profileName(data.profiles,entry.author_id)} · {entry.type==='settlement'?'تسوية':category?.name_ar??'عملية'}</strong><span>{entry.note||dateTimeLabel(entry.occurred_at)}</span></span><span className="entry-side"><b className={`entry-amount ${incoming?'deposit':'expense'}`}>{incoming?'+':'−'}{formatMinor(entry.amount_minor)} <small>ج</small></b>{entry.is_important&&<span className="tag"><Icon name="star" size={10}/> مهم</span>}{entry.is_exceptional&&<span className="tag"><Icon name="flag" size={10}/> استثنائي</span>}</span></button> }
function BillLine({ bill, name, estimated, onPay }: { bill:BillInstance; name:string; estimated?:number|null; onPay?:()=>void }) { const due=new Date(`${bill.due_date}T12:00:00`);const late=bill.status==='pending'&&due<new Date(Date.now()-86400000);return <div className="bill-row"><div className="bill-date"><b>{due.getDate()}</b><span>{due.toLocaleDateString('ar-EG',{month:'short'})}</span></div><div className="bill-info"><strong>{name}</strong><p className={late?'danger':''}>{late?'متأخرة · خلّصوها':bill.status==='paid'?'اتدفعت':'ميعادها قرب'}</p></div>{bill.status==='paid'?<span className="stamp">اتدفعت</span>:<><span className="amount">{estimated?`≈ ${formatMinor(estimated)} ج`:'المبلغ وقت الدفع'}</span>{onPay&&<button className="secondary-button" style={{minHeight:38,padding:'7px 10px'}} onClick={onPay}>سدّد</button>}</>}</div> }

function Home({ data }: { data:ReturnType<typeof useBaytnaData> }) { const navigate=useNavigate();const active=useMemo(()=>activeEntries(data.entries),[data.entries]);const balance=useMemo(()=>calculateBalance(data.entries),[data.entries]);const month=monthKey();const report=useMemo(()=>reportMonth(data.entries,month),[data.entries,month]);const currentMember=data.members.find((item)=>item.user_id===data.userId)??data.members.find((item)=>item.color_slot===1);const partnerMember=data.members.find((item)=>item.user_id!==currentMember?.user_id);const profile=data.profiles.find((item)=>item.id===data.userId)??data.profiles[0];const partner=data.profiles.find((item)=>item.id===partnerMember?.user_id);const bills=data.bills.filter((item)=>item.status==='pending').slice(0,2);const hour=cairoDateTime().hour;const greeting=hour<12?'صباح الخير':hour<18?'نهارك جميل':'مساء الخير';const due=calculateDues(data.entries,data.members.map((item)=>item.user_id)).find((item)=>item.userId===data.userId)?.dueMinor??0;return <><div className="page-heading"><div><div className="eyebrow">{greeting} يا {profile?.display_name??'أحمد'}</div><h1>بيتنا مع بعض</h1><p>كل حاجة في مكانها، وكل قرش محسوب.</p></div><div className="avatar-pair"><Avatar avatar={profile?.avatar_key} size="sm" slot={currentMember?.color_slot ?? 1}/><Avatar avatar={partner?.avatar_key} size="sm" slot={partnerMember?.color_slot ?? 2}/></div></div><BalanceHero value={balance.fundBalanceMinor} month={month}/><div className="quick-grid"><button className="quick-action quick-deposit" onClick={()=>navigate('/add?type=deposit')}><span><strong>زود الخزينة</strong><span>ضف دخل أو مرتب</span></span><Icon name="deposit"/></button><button className="quick-action quick-expense" onClick={()=>navigate('/add?type=expense')}><span><strong>سجّل مصروف</strong><span>في ضغطتين وخلاص</span></span><Icon name="expense"/></button></div><div className="section-heading"><h2>ملخص {monthLabel(month)}</h2><Link to="/reports">التفاصيل <Icon name="chevronLeft" size={13}/></Link></div><div className="summary-grid"><div className="paper-card summary-card"><div className="summary-label"><Icon name="arrowDown" size={14} className="success"/> دخلنا</div><div className="summary-value success">{formatMinor(report.deposits)} ج</div><div className="summary-change">إيداعات الشهر</div></div><div className="paper-card summary-card"><div className="summary-label"><Icon name="arrowUp" size={14} className="danger"/> صرفنا</div><div className="summary-value">{formatMinor(report.expenses)} ج</div><div className="summary-change">منهم {formatMinor(report.ownPocketExpenses)} من الجيب</div></div><div className="paper-card summary-card"><div className="summary-label"><Icon name="wallet" size={14} className="honey"/> ليا عند البيت</div><div className="summary-value honey">{formatMinor(Math.max(0,due))} ج</div><div className="summary-change">مستحقات {profile?.display_name ?? 'صاحب البيت'}</div></div></div><div className="section-heading"><h2>الفواتير القريبة</h2><Link to="/bills">كل الفواتير <Icon name="chevronLeft" size={13}/></Link></div>{bills.length?<div className="list">{bills.map((bill)=>{const template=data.templates.find((item)=>item.id===bill.template_id);return <BillLine key={bill.id} bill={bill} name={template?.name??'فاتورة'} estimated={template?.estimated_amount_minor} onPay={()=>navigate(`/bills?pay=${bill.id}`)}/>})}</div>:<div className="paper-card"><Empty icon="check" title="مفيش فواتير مستعجلة" text="لما فاتورة تقرب هتظهر هنا عند الاتنين."/></div>}<div className="section-heading"><h2>آخر حركة</h2><Link to="/feed">افتح السجل <Icon name="chevronLeft" size={13}/></Link></div><div className="list">{active.slice().reverse().slice(0,5).map((entry)=><Entry key={entry.id} entry={entry} data={data}/>)}</div><div className="paper-card card-pad" style={{marginTop:16,display:'flex',gap:10,alignItems:'flex-start'}}><span className="setting-icon" style={{color:'var(--olive)',background:'rgba(107,122,58,.14)',width:34,height:34,display:'grid',placeItems:'center',borderRadius:11}}><Icon name="shield" size={18}/></span><div><strong style={{fontSize:12}}>بياناتكم معاكم حتى من غير نت</strong><p style={{color:'var(--muted)',fontSize:10,lineHeight:1.7,margin:'4px 0 0'}}>بنسجل على الموبايل الأول، ولما الشبكة ترجع بنبعت من غير تكرار.</p></div></div></> }
function BalanceHero({ value, month }: { value:number; month:string }) { const level=Math.min(90,Math.max(12,48+value/1000000*28));const y=150-level*1.08;return <section className="hero-balance"><div className="balance-copy"><div><span className="eyebrow">رصيد خزينة البيت</span><div className={`balance-number ${value<0?'balance-negative':''}`}>{formatMinor(value)}<small>جنيه</small></div></div><span className="tag" style={{background:'rgba(242,232,213,.14)',color:'#F2E8D5'}}><Icon name="check" size={12}/> على السكة</span></div><div className="jar-wrap"><svg className="jar" viewBox="0 0 260 185"><defs><clipPath id="jarClip"><path d="M54 27h152l8 21v92c0 16-12 27-28 27H74c-16 0-28-11-28-27V48l8-21Z"/></clipPath></defs><path d="M54 27h152l8 21v92c0 16-12 27-28 27H74c-16 0-28-11-28-27V48l8-21Z" fill="#F2E8D5" fillOpacity=".14" stroke="#F2E8D5" strokeWidth="3"/><g clipPath="url(#jarClip)"><rect x="40" y={y} width="180" height="150" fill={value<0?'#B83A2E':'#6B7A3A'} opacity=".9"/><path d={`M40 ${y}q30-10 60 0t60 0 60 0v20H40Z`} fill="#D9A441" opacity=".35"/><g fill="#D9A441" stroke="#8F6A23"><circle className="jar-coin" cx="82" cy={Math.max(y+15,90)} r="8"/><circle className="jar-coin" cx="126" cy={Math.max(y+28,110)} r="7"/><circle className="jar-coin" cx="173" cy={Math.max(y+12,97)} r="8"/></g></g><path d="M51 27h158M58 18h144v13H58z" fill="#D9C9A7" stroke="#F2E8D5" strokeWidth="3"/></svg></div><div className="hero-footnote"><span>{value<0?'الخزينة محتاجة دعم':'الخزينة واقفة على رجلها'}</span><span>حتى {monthLabel(month)}</span></div></section> }
