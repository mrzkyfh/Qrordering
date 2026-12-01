import { NavLink, useLocation } from 'react-router'
import { useState } from 'react'
import logo from '@/assets/mejaku-icon.svg'
import { cn } from '@/lib/utils'
import { useAuth } from '@/hooks/useAuth'
import { ScrollArea } from '@/components/ui/scroll-area'
import { Button } from '@/components/ui/button'

type NavItem = { label: string; href: string; match?: string[]; badge?: string; children?: Array<{ label: string; href: string }> }

const groups: Array<{ label: string; items: NavItem[] }> = [
  { label: 'Utama', items: [
    { label: 'Dashboard', href: '/admin/dashboard' },
    { label: 'Pesanan', href: '/admin/orders', badge: '0' },
    { label: 'Pembayaran', href: '/admin/payments', badge: '0' },
    { label: 'Operasional', href: '/admin/qr-codes', match: ['/admin/tables'] },
  ] },
  { label: 'Katalog', items: [
    { label: 'Produk', href: '/admin/menu', match: ['/admin/stock', '/admin/categories', '/admin/extras'], children: [
      { label: 'Menu dan stok', href: '/admin/menu' },
      { label: 'Kategori', href: '/admin/categories' },
      { label: 'Opsi dan topping', href: '/admin/extras' },
    ] },
    { label: 'Promosi', href: '/admin/promos', children: [{ label: 'Daftar promo', href: '/admin/promos' }] },
  ] },
  { label: 'Manajemen', items: [
    { label: 'Laporan', href: '/admin/reports' },
    { label: 'SDM', href: '/admin/staff' },
    { label: 'Pengaturan', href: '/admin/settings', match: ['/admin/receipt', '/admin/print-stations', '/admin/charges', '/admin/taxes'], children: [
      { label: 'Umum', href: '/admin/settings' },
      { label: 'Cetak struk', href: '/admin/receipt' },
    ] },
  ] },
]

function isCurrent(pathname: string, item: NavItem) {
  return pathname === item.href || item.match?.some((path) => pathname.startsWith(path)) === true
}

function SidebarLink({ item, onNavigate }: { item: NavItem; onNavigate?: () => void }) {
  const { pathname } = useLocation()
  const active = isCurrent(pathname, item)
  return <div>
    <NavLink to={item.href} onClick={onNavigate} className={cn(
      'relative flex h-[38px] items-center rounded-r-lg px-4 text-sm transition-colors',
      active
        ? 'bg-[#F0FDFA] font-bold text-[#115E59] before:absolute before:inset-y-0 before:left-0 before:w-[3px] before:bg-[#0F766E]'
        : 'font-medium text-slate-700 hover:bg-slate-50',
    )}>
      <span>{item.label}</span>
      {item.badge && <span className={cn('ml-auto rounded-full px-2 py-0.5 text-[11px] font-bold', item.label === 'Pembayaran' ? 'bg-amber-100 text-amber-900' : 'bg-[#CCFBF1] text-[#115E59]')}>{item.badge}</span>}
    </NavLink>
    {active && item.children && <div className="ml-4 border-l border-slate-200 py-1 pl-3">
      {item.children.map((child) => <NavLink key={child.href} to={child.href} onClick={onNavigate} className={({ isActive }) => cn('block rounded-md px-3 py-2 text-xs', isActive ? 'font-bold text-[#0F766E]' : 'text-slate-500 hover:text-slate-900')}>{child.label}</NavLink>)}
    </div>}
  </div>
}

export function Sidebar({ onNavigate }: { onNavigate?: () => void }) {
  const { signOut, profile } = useAuth()
  const [signingOut, setSigningOut] = useState(false)
  const canManage = profile?.role === 'owner' || profile?.role === 'admin' || profile?.role === 'manajer'
  const visibleGroups = canManage ? groups : [{ label: 'Utama', items: groups[0].items.slice(0, 2) }]

  async function handleSignOut() {
    if (signingOut) return
    setSigningOut(true)
    try { await signOut() } catch { /* ignore */ }
    window.location.replace('/login')
  }

  return <aside className="flex h-full w-[268px] shrink-0 flex-col border-r border-sidebar-border bg-white text-sidebar-foreground">
    <div className="flex h-[72px] items-center gap-3 border-b border-sidebar-border px-5">
      <img src={logo} alt="Logo mejaku" className="h-10 w-10 shrink-0" />
      <div><div className="text-xl font-extrabold leading-5 tracking-tight">mejaku</div><div className="mt-1 text-[11px] font-medium text-slate-500">Panel owner</div></div>
    </div>
    <ScrollArea className="flex-1 py-4"><nav className="space-y-5 pr-3">
      {visibleGroups.map((group) => <section key={group.label}>
        <div className="mb-1 px-5 text-[10px] font-bold uppercase tracking-[0.16em] text-slate-400">{group.label}</div>
        <div className="space-y-0.5">{group.items.map((item) => <SidebarLink key={item.href} item={item} onNavigate={onNavigate} />)}</div>
      </section>)}
    </nav></ScrollArea>
    <div className="border-t border-sidebar-border p-3">
      <div className="mb-2 rounded-xl bg-slate-50 px-3 py-3"><div className="truncate text-sm font-bold">{profile?.full_name || 'Akun owner'}</div><div className="mt-0.5 text-xs capitalize text-slate-500">{profile?.role || 'owner'}</div></div>
      <Button type="button" variant="ghost" onClick={handleSignOut} disabled={signingOut} className="h-10 w-full justify-start px-3 text-sm text-slate-700 hover:bg-red-50 hover:text-red-700">{signingOut ? 'Keluar...' : 'Keluar'}</Button>
    </div>
  </aside>
}
