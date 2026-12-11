import type { CSSProperties } from 'react'
import { Icon } from '../icons'

export function BaytnaMark({ size = 54, label = true }: { size?: number; label?: boolean }) {
  return <div className="brand-lockup" style={{ '--brand-size': `${size}px` } as CSSProperties}>
    <svg className="brand-mark" viewBox="0 0 120 120" role="img" aria-label="شعار بيتنا">
      <path d="M16 58 60 18l44 40" fill="none" stroke="currentColor" strokeWidth="6" strokeLinecap="round" strokeLinejoin="round" />
      <path d="M28 47v53h64V47" fill="none" stroke="currentColor" strokeWidth="6" strokeLinecap="round" strokeLinejoin="round" />
      <path d="M60 88C40 74 40 58 52 58c5 0 8 4 8 4V88Z" fill="#C4572F" />
      <path d="M60 88c20-14 20-30 8-30-5 0-8 4-8 4V88Z" fill="#1F6F6B" />
      <path d="M60 63v25" stroke="currentColor" strokeWidth="2" opacity=".38" />
    </svg>
    {label && <div><strong>بيتنا</strong><span>فلوسنا في بيت واحد</span></div>}
  </div>
}

export function Avatar({ avatar = 'a1', name, size = 'md', slot = 1 }: { avatar?: string; name?: string; size?: 'sm' | 'md' | 'lg'; slot?: 1 | 2 }) {
  const hair = ['#2B2118', '#51372B', '#30201A', '#6D3E2E', '#2B2118', '#4A2A1D', '#6B4B35', '#362419'][Number(avatar.replace('a', '')) - 1] ?? '#2B2118'
  return <div className={`avatar avatar-${size} avatar-slot-${slot}`} title={name} aria-label={name}>
    <svg viewBox="0 0 52 52" role="img"><circle cx="26" cy="26" r="24" fill="var(--surface-strong)"/><path d="M12 42c1-8 7-12 14-12s13 4 14 12" fill={slot === 1 ? '#C4572F' : '#1F6F6B'} opacity=".88"/><circle cx="26" cy="22" r="10" fill="#D8A077"/><path d="M16 21c0-9 4-14 11-14 6 0 10 4 10 11-3-2-5-5-6-8-3 5-8 8-15 8Z" fill={hair}/><circle cx="22" cy="22" r="1" fill="#2B2118"/><circle cx="30" cy="22" r="1" fill="#2B2118"/><path d="M23 26c2 1 4 1 6 0" fill="none" stroke="#9D5A49" strokeWidth="1.2" strokeLinecap="round"/></svg>
  </div>
}

export function PaperGrain() { return <div className="paper-grain" aria-hidden="true" /> }
