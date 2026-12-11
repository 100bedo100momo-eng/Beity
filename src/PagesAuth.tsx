import { useEffect, useState } from 'react'
import { Link, useNavigate } from 'react-router-dom'
import { Icon } from './ui/icons'
import { Avatar, BaytnaMark } from './ui/painters/Brand'
import { currentUserId, db, enqueue, setCurrentContext } from './data/local/db'
import { hydrateLocalUser, supabase } from './data/remote/supabase'
import { newId } from './core/ids'
import { type Household, type Membership } from './types'
import { Empty, Heading, type Data } from './PagesFund'

function errorMessage(error: unknown, fallback: string): string {
  const message = (error as { message?: string } | null)?.message
  return message || fallback
}

export function Pair({ data, show }: { data: Data; show: (message: string) => void }) {
  const [mode, setMode] = useState<'create' | 'join'>('create')
  const [code, setCode] = useState('')
  const [created, setCreated] = useState('')
  const [ownerName, setOwnerName] = useState('شريكك')
  const [houseName, setHouseName] = useState('بيتنا')
  const [preview, setPreview] = useState(false)
  const [waiting, setWaiting] = useState(false)
  const [busy, setBusy] = useState(false)
  const active = data.members.length >= 2
  const currentMember = data.members.find((member) => member.user_id === data.userId) ?? data.members.find((member) => member.color_slot === 1)
  const partnerMember = data.members.find((member) => member.user_id !== currentMember?.user_id)
  const currentUser = data.profiles.find((profile) => profile.id === data.userId) ?? data.profiles[0]
  const pendingJoin = data.notifications.filter((item) => item.kind === 'join_request')
  const pendingUnlink = data.notifications.filter((item) => item.kind === 'unlink_requested')

  useEffect(() => {
    let activeEffect = true
    void Promise.all([db.meta.get('pairing-code'), db.meta.get('pending-join-code')]).then(([pairing, pending]) => {
      if (!activeEffect) return
      if (pairing?.value) { setCreated(String(pairing.value)); setMode('create'); setWaiting(true) }
      if (pending?.value) { setCode(String(pending.value)); setMode('join'); setWaiting(true) }
    })
    return () => { activeEffect = false }
  }, [])

  useEffect(() => {
    if (data.members.length === 1) setWaiting(true)
    if (data.members.length >= 2) void Promise.all([db.meta.delete('pairing-code'), db.meta.delete('pending-join-code')])
  }, [data.members.length])

  const create = async () => {
    setBusy(true)
    try {
      if (!supabase) {
        await db.meta.put({ key: 'pairing-code', value: 'BAYTNA22' })
        setCreated('BAYTNA22')
        setWaiting(true)
        show('الكود جاهز — ابعته لشريكك')
        return
      }
      const result = await supabase.rpc('create_household', { p_name: 'بيتنا' })
      if (result.error || !result.data?.ok) { show(errorMessage(result.error, 'الكود مش جاهز دلوقتي، جرّب تاني')); return }
      const householdId = String(result.data.household_id)
      const userId = await currentUserId()
      const now = new Date().toISOString()
      const household: Household = { id: householdId, name: 'بيتنا', status: 'pending', currency: 'EGP', timezone: 'Africa/Cairo', large_amount_minor: 500000, created_by: userId, created_at: now }
      const membership: Membership = { id: newId(), user_id: userId, household_id: householdId, color_slot: 1, joined_at: now }
      await db.households.put(household)
      await db.memberships.put(membership)
      await db.meta.put({ key: 'pairing-code', value: String(result.data.code) })
      await setCurrentContext(userId, householdId)
      setCreated(String(result.data.code))
      setWaiting(true)
      show('البيت اتفتح — ابعت الكود لشريكك')
    } catch (error) { show(errorMessage(error, 'حصلت مشكلة، جرّب تاني')) } finally { setBusy(false) }
  }

  const previewCode = async () => {
    const normalized = code.toUpperCase().trim()
    if (!/^[A-HJ-NP-Z2-9]{8}$/.test(normalized)) { show('الكود ٨ حروف وأرقام من غير ١ وI وO'); return }
    setBusy(true)
    try {
      if (!supabase) { setOwnerName('صاحب البيت'); setHouseName('بيت تجريبي'); setPreview(true); return }
      const result = await supabase.rpc('preview_pairing_code', { p_code: normalized })
      if (result.error || !result.data?.ok) { show('الكود مش صحيح أو انتهت صلاحيته'); return }
      setOwnerName(String(result.data.owner_name ?? 'شريكك'))
      setHouseName(String(result.data.household_name ?? 'بيتنا'))
      setPreview(true)
    } finally { setBusy(false) }
  }

  const join = async () => {
    setBusy(true)
    try {
      const normalized = code.toUpperCase()
      if (!supabase) { await db.meta.put({ key: 'pending-join-code', value: normalized }); setWaiting(true); show('طلب الربط اتبعت — الطرف الأول يوافق من موبايله'); return }
      const result = await supabase.rpc('request_join', { p_code: normalized })
      if (result.error || !result.data?.ok) { show('البيت اتملى أو الكود مش صالح'); return }
      await db.meta.put({ key: 'pending-join-code', value: normalized })
      setWaiting(true)
      show('طلب الربط اتبعت — هنستنى موافقة شريكك')
    } finally { setBusy(false) }
  }

  const decide = async (requestId: string, approve: boolean) => {
    if (!supabase) return
    setBusy(true)
    try {
      const result = await supabase.rpc('decide_join', { p_request_id: requestId, p_approve: approve })
      if (result.error || !result.data?.ok) { show('الطلب اتغير، حدّثي الشاشة وجربي تاني'); return }
      show(approve ? 'شريكك دخل البيت' : 'رفضنا الطلب بهدوء')
    } finally { setBusy(false) }
  }

  const regenerate = async () => {
    if (!supabase) {
      const next = `BAYTNA${Math.floor(Math.random() * 90 + 10)}`
      await db.meta.put({ key: 'pairing-code', value: next })
      setCreated(next)
      show('طلعنا كود جديد')
      return
    }
    const result = await supabase.rpc('regenerate_pairing_code')
    if (result.error || !result.data?.ok) show('الكود القديم لسه شغّال، جرّب بعدين')
    else { await db.meta.put({ key: 'pairing-code', value: String(result.data.code) }); setCreated(String(result.data.code)); show('طلعنا كود جديد، القديم اتقفل') }
  }

  const requestUnlink = async () => {
    if (!window.confirm('فك الارتباط بيبدأ مهلة أمان ٧ أيام. نكمل؟')) return
    if (!supabase) { show('في النسخة المتصلة، شريكك هيوافق أو يرفض خلال المهلة'); return }
    const result = await supabase.rpc('request_unlink')
    if (result.error || !result.data?.ok) show('الطلب مش جاهز دلوقتي')
    else show('طلب فك الارتباط اتبعت — فيه مهلة أمان ٧ أيام')
  }

  const respondUnlink = async (action: 'approve' | 'reject') => {
    if (!supabase) return
    const result = await supabase.rpc('respond_unlink', { p_action: action })
    if (result.error || !result.data?.ok) show('الطلب اتغير أو مش من حقك ترد عليه')
    else show(action === 'approve' ? 'اتفقنا على فك الارتباط' : 'البيت فضل مربوط')
  }

  return <>
    <Heading title="الربط والبيت" subtitle="شخصين بس، وبيت واحد شايلكم." />
    {active ? <div className="paper-card card-pad"><div className="pair-wait"><div className="waiting-heart"><Icon name="heart" /></div><h2>إنتوا مربوطين</h2><p>{currentUser?.display_name ?? 'إنت'} وشريكك في بيت واحد — الحساب عندكم الاتنين.</p><div className="avatar-pair" style={{ justifyContent: 'center', marginTop: 17 }}><Avatar avatar={data.profiles.find((p) => p.id === currentMember?.user_id)?.avatar_key ?? data.profiles[0]?.avatar_key} size="lg" slot={currentMember?.color_slot ?? 1} /><Avatar avatar={data.profiles.find((p) => p.id === partnerMember?.user_id)?.avatar_key ?? data.profiles[1]?.avatar_key} size="lg" slot={partnerMember?.color_slot ?? 2} /></div><button className="secondary-button" style={{ marginTop: 20 }} onClick={() => void requestUnlink()}><Icon name="unlink" size={16} /> اطلب فك الارتباط</button>{pendingUnlink.map((item) => <div className="paper-card card-pad" style={{ marginTop: 12 }} key={item.id}><strong>شريكك طلب فك الارتباط</strong><p>فيه مهلة أمان قبل التنفيذ.</p><div className="button-row"><button className="secondary-button" onClick={() => void respondUnlink('reject')}>نكمّل سوا</button><button className="primary-button" onClick={() => void respondUnlink('approve')}>أوافق</button></div></div>)}</div></div> : <>
      <div className="segmented"><button className={mode === 'create' ? 'active' : ''} onClick={() => setMode('create')}>ابدأ بيت جديد</button><button className={mode === 'join' ? 'active' : ''} onClick={() => setMode('join')}>ادخل كود شريكك</button></div>
      <div className="paper-card form-card" style={{ marginTop: 13 }}>
        {mode === 'create' ? (!created ? <><Empty icon="home" title="بيتكم يبدأ من هنا" text="كود واحد، وبيت يتفتح على موبايلين." /><button className="primary-button full-button" disabled={busy} onClick={() => void create()}><Icon name="heart" size={17} /> {busy ? 'بنفتح البيت...' : 'ابدأ بيت جديد'}</button></> : <div className="pair-wait"><div className="waiting-heart"><Icon name="heart" /></div><h2>مستنيين شريكك</h2><p>ابعتيله الكود، ولما يطلب الربط هنقولك.</p><div className="pair-code">{created}</div><div className="button-row"><button className="secondary-button" onClick={() => { void navigator.clipboard?.writeText(created); show('الكود اتنسخ') }}><Icon name="copy" size={16} /> نسخ</button><button className="secondary-button" onClick={() => navigator.share ? void navigator.share({ title: 'بيتنا', text: `ادخل بيتنا بالكود ${created}` }) : show('انسخ الكود وابعتُه لشريكك')}><Icon name="share" size={16} /> مشاركة</button></div><button className="secondary-button full-button" style={{ marginTop: 10 }} onClick={() => void regenerate()}>طلع كود جديد</button><div className="countdown">صالح ٢٤ ساعة · بيتحدّث لحظيًا</div>{pendingJoin.map((item) => <div className="paper-card card-pad" style={{ marginTop: 12, textAlign: 'start' }} key={item.id}><strong>{String(item.payload.requester_name ?? 'شريكك')} عايز يدخل البيت</strong><div className="button-row" style={{ marginTop: 10 }}><button className="secondary-button" onClick={() => void decide(String(item.payload.request_id ?? ''), false)}>مش دلوقتي</button><button className="primary-button" onClick={() => void decide(String(item.payload.request_id ?? ''), true)}>وافق</button></div></div>)}</div>) : (!preview ? <><div className="field"><label>كود شريكك</label><input className="input pair-code" value={code} onChange={(event) => setCode(event.target.value.toUpperCase().replace(/[^A-HJ-NP-Z2-9]/g, '').slice(0, 8))} placeholder="ABCD2345" maxLength={8} dir="ltr" /></div><button className="primary-button full-button" disabled={busy} onClick={() => void previewCode()}><Icon name="search" size={17} /> شوف البيت</button></> : <><div className="pair-wait"><Avatar avatar="a2" size="lg" slot={1} /><h2>{houseName}</h2><p>هتربط حسابك مع {ownerName}؟ راجع الاسم قبل ما تطلب.</p></div><div className="button-row"><button className="secondary-button" onClick={() => setPreview(false)}>رجوع</button><button className="primary-button" disabled={busy} onClick={() => void join()}><Icon name="link" size={17} /> اطلب الربط</button></div></>)}
      </div>
      {waiting && mode === 'join' && <div className="paper-card card-pad" style={{ marginTop: 12, textAlign: 'center' }}><span className="tag"><Icon name="clock" size={12} /> في انتظار الموافقة</span></div>}
    </>}
  </>
}

export function Welcome() {
  const navigate = useNavigate()
  return <div className="auth-page"><div className="auth-panel"><BaytnaMark size={82} /><div className="paper-card card-pad" style={{ marginTop: 25, textAlign: 'center' }}><div className="empty-illustration" style={{ marginBottom: 12, color: 'var(--rose)' }}><Icon name="heart" size={42} /></div><h1>فلوسنا في بيت واحد</h1><p>بيتنا بيخلي الحساب بينكم واضح، دافي، وموجود حتى لو النت غاب.</p><button className="primary-button full-button" onClick={() => navigate('/auth')}>يلا نبدأ</button><button className="secondary-button full-button" style={{ marginTop: 9 }} onClick={() => navigate('/')}>شوفوا بيتنا الأول</button></div><p style={{ textAlign: 'center', marginTop: 17, fontSize: 11, color: 'var(--muted)' }}>أوفلاين أولاً · بالقروش · لشخصين بس</p></div></div>
}

export function Auth() {
  const navigate = useNavigate()
  const [mode, setMode] = useState<'login' | 'signup' | 'forgot'>('login')
  const [email, setEmail] = useState('')
  const [password, setPassword] = useState('')
  const [name, setName] = useState('')
  const [message, setMessage] = useState('')
  const [busy, setBusy] = useState(false)
  const submit = async () => {
    if (mode !== 'forgot' && password.length < 8) { setMessage('كلمة السر لازم تكون ٨ حروف على الأقل.'); return }
    if (!/^\S+@\S+\.\S+$/.test(email)) { setMessage('اكتب الإيميل بشكل صحيح.'); return }
    setBusy(true)
    try {
      if (!supabase) { setMessage('دخلناك على نسخة العرض المحلية. بياناتك التجريبية محفوظة على الجهاز.'); window.setTimeout(() => navigate(mode === 'signup' ? '/onboarding' : '/'), 350); return }
      const result = mode === 'signup'
        ? await supabase.auth.signUp({ email, password, options: { data: { display_name: name.trim() || 'صاحب البيت' } } })
        : mode === 'login'
          ? await supabase.auth.signInWithPassword({ email, password })
          : await supabase.auth.resetPasswordForEmail(email, { redirectTo: `${window.location.origin}/auth` })
      if (result.error) { setMessage(result.error.message); return }
      if (mode === 'forgot') { setMessage('الرابط اتبعت على إيميلك.'); return }
      const resultData = result.data as { user?: Parameters<typeof hydrateLocalUser>[0] | null; session?: unknown | null }
      if (resultData.user) await hydrateLocalUser(resultData.user)
      if (!resultData.session) { setMessage('راجعي إيميلك للتأكيد، وبعدها نكمل الربط.'); return }
      setMessage('تمام، كمّلنا.')
      window.setTimeout(() => navigate(mode === 'signup' ? '/onboarding' : '/'), 350)
    } catch (error) { setMessage(errorMessage(error, 'حصلت مشكلة في الدخول')) } finally { setBusy(false) }
  }
  const google = async () => {
    if (!supabase) { setMessage('نسخة العرض المحلية جاهزة — استخدم دخول الإيميل للتجربة.'); return }
    const result = await supabase.auth.signInWithOAuth({ provider: 'google', options: { redirectTo: window.location.origin } })
    if (result.error) setMessage(result.error.message)
  }
  return <div className="auth-page"><div className="auth-panel"><Link to="/"><BaytnaMark size={63} /></Link><h1 style={{ marginTop: 25 }}>{mode === 'login' ? 'نورت بيتنا' : mode === 'signup' ? 'اعمل حسابك' : 'نرجّع كلمة السر'}</h1><p>{mode === 'login' ? 'دخل من موبايلك، وبيتنا هيفضل فاكر جلستك حتى لو النت فصل.' : mode === 'signup' ? 'حساب مستقل لكل واحد فيكم، والربط بكود آمن.' : 'اكتب إيميلك وهنبعتلك رابط يرجّعك.'}</p><div className="paper-card form-card"><div className="field">{mode === 'signup' && <><label>اسمك الظاهر</label><input className="input" value={name} onChange={(event) => setName(event.target.value)} placeholder="مثلاً: رنا" /></>}<label>الإيميل</label><input className="input" type="email" value={email} onChange={(event) => setEmail(event.target.value)} placeholder="name@example.com" dir="ltr" /></div>{mode !== 'forgot' && <div className="field"><label>كلمة السر</label><input className="input" type="password" value={password} onChange={(event) => setPassword(event.target.value)} placeholder="٨ حروف أو أكتر" dir="ltr" /></div>}{message && <p className="tag tag-muted" style={{ lineHeight: 1.7, whiteSpace: 'normal', marginBottom: 13 }}>{message}</p>}<button className="primary-button full-button" disabled={busy} onClick={() => void submit()}>{busy ? 'ثواني...' : mode === 'login' ? 'دخول' : mode === 'signup' ? 'اعمل حساب' : 'ابعت الرابط'}</button></div><div className="auth-switch">{mode === 'login' ? <><button onClick={() => setMode('forgot')}>نسيت كلمة السر؟</button> · <button onClick={() => setMode('signup')}>لسه جديد؟ اعمل حساب</button></> : <button onClick={() => setMode('login')}>رجوع لتسجيل الدخول</button>}</div><button className="secondary-button full-button" style={{ marginTop: 18 }} onClick={() => void google()}>الدخول بجوجل</button></div></div>
}

export function Onboarding() {
  const navigate = useNavigate()
  const [step, setStep] = useState(1)
  const [name, setName] = useState('')
  const [avatar, setAvatar] = useState('a2')
  const finish = async () => {
    const id = await currentUserId()
    const existing = await db.profiles.get(id)
    const now = new Date().toISOString()
    const nextProfile = { id, display_name: name.trim() || existing?.display_name || 'صاحب البيت', avatar_key: avatar, locale: 'ar' as const, theme: existing?.theme ?? 'system' as const, digits: existing?.digits ?? 'latin' as const, hide_amounts_in_push: existing?.hide_amounts_in_push ?? false, created_at: existing?.created_at ?? now, updated_at: now }
    await db.profiles.put(nextProfile)
    await enqueue({ table: 'profiles', operation: 'upsert', payload: { id, display_name: nextProfile.display_name, avatar_key: avatar }, dedupe_key: `profile:${id}` })
    if (supabase) {
      await supabase.auth.updateUser({ data: { display_name: name.trim() || 'صاحب البيت', avatar_key: avatar } })
      await supabase.from('profiles').update({ display_name: name.trim() || 'صاحب البيت', avatar_key: avatar }).eq('id', id)
    }
    navigate('/pair')
  }
  return <div className="onboarding-shell"><BaytnaMark size={62} /><div className="progress-dots"><span className="active" /><span className={step >= 2 ? 'active' : ''} /><span className={step >= 3 ? 'active' : ''} /></div>{step === 1 && <div className="paper-card form-card"><h1 style={{ fontFamily: 'Marhey', fontSize: 28, fontWeight: 500, margin: 0 }}>نقولك إيه؟</h1><p style={{ color: 'var(--muted)', fontSize: 12, lineHeight: 1.8 }}>الاسم ده هيظهر لشريكك في العمليات والإشعارات.</p><div className="field"><label>اسمك الظاهر</label><input className="input" value={name} onChange={(event) => setName(event.target.value)} placeholder="مثلاً: أحمد" autoFocus /></div><button className="primary-button full-button" onClick={() => setStep(2)}>نكمل <Icon name="chevronLeft" size={16} /></button></div>}{step === 2 && <div className="paper-card form-card"><h1 style={{ fontFamily: 'Marhey', fontSize: 28, fontWeight: 500, margin: 0 }}>اختار شخصيتك</h1><p style={{ color: 'var(--muted)', fontSize: 12 }}>اختار الرسمة اللي شبهك.</p><div className="avatar-picker">{Array.from({ length: 8 }, (_, index) => `a${index + 1}`).map((key, index) => <button className={`avatar-pick ${avatar === key ? 'selected' : ''}`} key={key} onClick={() => setAvatar(key)}><Avatar avatar={key} size="md" slot={1} /><span>شخصية {index + 1}</span></button>)}</div><button className="primary-button full-button" onClick={() => setStep(3)}>حلوة <Icon name="chevronLeft" size={16} /></button></div>}{step === 3 && <div className="paper-card form-card"><h1 style={{ fontFamily: 'Marhey', fontSize: 28, fontWeight: 500, margin: 0 }}>خليه جنبك</h1><p style={{ color: 'var(--muted)', fontSize: 12, lineHeight: 1.9 }}>ثبّت بيتنا على الشاشة الرئيسية عشان يفضل جاهز حتى من غير نت. الإشعارات بتحتاج التثبيت على iPhone.</p><div className="install-steps"><div className="install-step"><b>١</b> Safari</div><div className="install-step"><b>٢</b> مشاركة</div><div className="install-step"><b>٣</b> الشاشة الرئيسية</div></div><button className="primary-button full-button" style={{ marginTop: 17 }} onClick={() => void finish()}>نبدأ بيتنا <Icon name="heart" size={17} /></button></div>}</div>
}
