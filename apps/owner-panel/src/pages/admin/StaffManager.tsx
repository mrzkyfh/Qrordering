import { useState } from 'react'
import { useQuery } from '@tanstack/react-query'
import { supabase } from '@/lib/supabase'
import { useOutlet } from '@/hooks/useOutlet'
import { useAuth } from '@/hooks/useAuth'
import { PageHeader } from '@/components/ui/PageHeader'
import { NoOutlet } from '@/components/ui/NoOutlet'
import { DataTable } from '@/components/ui/DataTable'
import { Badge } from '@/components/ui/badge'
import { Button } from '@/components/ui/button'
import { Input } from '@/components/ui/input'
import { Dialog, DialogContent, DialogFooter, DialogHeader, DialogTitle } from '@/components/ui/dialog'
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from '@/components/ui/select'
import {
  useCreateDevice,
  useCreateStaff,
  useChangeDevicePassword,
  useDeleteStaff,
  useSetStaffPin,
  useUpdateStaff,
  type StaffRole,
} from '@/hooks/queries/useStaff'
import { useToast } from '@/hooks/use-toast'
import { humanizeError } from '@/lib/errorMessage'
import { ChefHat, KeyRound, LockKeyhole, Pencil, ShieldCheck, Smartphone, Trash2, UserRound, Users } from 'lucide-react'
import { format } from 'date-fns'
import { id } from 'date-fns/locale'
import {
  PROFILE_SELECT_COLUMNS,
  type Profile,
  type UserRole,
} from '@/types/database'

const ROLE_LABELS: Record<UserRole, string> = {
  owner: 'Owner', admin: 'Admin', manajer: 'Pelayan', kasir: 'Pelayan', pelanggan: 'Akun Perangkat',
}

const VISIBLE_ROLES: UserRole[] = ['manajer', 'kasir', 'pelanggan']
const OWNER_VISIBLE_ROLES: UserRole[] = ['owner', 'admin', 'manajer', 'kasir', 'pelanggan']

function useStaff(outletId: string, roles: UserRole[]) {
  return useQuery({
    queryKey: ['staff', outletId, roles],
    queryFn: async () => {
      const { data, error } = await supabase
        .from('profiles').select(PROFILE_SELECT_COLUMNS)
        .eq('outlet_id', outletId)
        .in('role', roles)
        .order('full_name')
      if (error) throw error
      return data as Profile[]
    },
    enabled: !!outletId,
  })
}

export default function AdminStaffManager() {
  const { activeOutletId, activeOutlet } = useOutlet()
  const { isOwner, profile } = useAuth()
  const roles = isOwner() ? OWNER_VISIBLE_ROLES : VISIBLE_ROLES
  const { data: staff = [], isLoading } = useStaff(activeOutletId ?? '', roles)
  const createStaff = useCreateStaff()
  const createDevice = useCreateDevice()
  const updateStaff = useUpdateStaff()
  const setStaffPin = useSetStaffPin()
  const deleteStaff = useDeleteStaff()
  const changeDevicePassword = useChangeDevicePassword()
  const { toast } = useToast()
  const [createOpen, setCreateOpen] = useState(false)
  const [name, setName] = useState('')
  const [email, setEmail] = useState('')
  const [password, setPassword] = useState('')
  const [pin, setPin] = useState('')
  const [role, setRole] = useState<StaffRole>('kasir')
  const [deviceOpen, setDeviceOpen] = useState(false)
  const [deviceName, setDeviceName] = useState('Perangkat Pesanan & Dapur')
  const [deviceEmail, setDeviceEmail] = useState('')
  const [devicePassword, setDevicePassword] = useState('')
  const [editTarget, setEditTarget] = useState<Profile | null>(null)
  const [editName, setEditName] = useState('')
  const [editRole, setEditRole] = useState<StaffRole>('kasir')
  const [editActive, setEditActive] = useState(true)
  const [pinTarget, setPinTarget] = useState<Profile | null>(null)
  const [newPin, setNewPin] = useState('')
  const [passwordTarget, setPasswordTarget] = useState<Profile | null>(null)
  const [newPassword, setNewPassword] = useState('')
  const [deleteTarget, setDeleteTarget] = useState<Profile | null>(null)

  function openEdit(profile: Profile) {
    setEditTarget(profile)
    setEditName(profile.full_name)
    setEditRole(profile.role === 'admin' || profile.role === 'manajer' ? profile.role : 'kasir')
    setEditActive(profile.is_active)
  }

  async function submitEdit() {
    if (!editTarget || editName.trim().length < 2) {
      toast({ title: 'Nama pengguna minimal 2 karakter', variant: 'destructive' }); return
    }
    try {
      await updateStaff.mutateAsync({
        id: editTarget.id,
        updates: {
          full_name: editName.trim(),
          ...(editTarget.role === 'pelanggan' ? {} : { role: editRole }),
          is_active: editActive,
        },
      })
      toast({ title: 'Data pengguna berhasil diperbarui' })
      setEditTarget(null)
    } catch (error) {
      toast({ title: 'Gagal memperbarui pengguna', description: humanizeError(error), variant: 'destructive' })
    }
  }

  async function submitDevicePassword() {
    if (!passwordTarget || newPassword.length < 8) {
      toast({ title: 'Password minimal 8 karakter', variant: 'destructive' }); return
    }
    try {
      await changeDevicePassword.mutateAsync({ userId: passwordTarget.id, password: newPassword })
      toast({ title: `Password ${passwordTarget.full_name} berhasil diubah` })
      setPasswordTarget(null); setNewPassword('')
    } catch (error) {
      toast({ title: 'Gagal mengubah password perangkat', description: humanizeError(error), variant: 'destructive' })
    }
  }

  async function submitPin() {
    if (!pinTarget || !/^\d{4}$/.test(newPin)) {
      toast({ title: 'PIN harus terdiri dari 4 digit', variant: 'destructive' }); return
    }
    try {
      await setStaffPin.mutateAsync({ userId: pinTarget.id, pin: newPin })
      toast({ title: `PIN ${pinTarget.full_name} berhasil diubah` })
      setPinTarget(null); setNewPin('')
    } catch (error) {
      toast({ title: 'Gagal mengubah PIN', description: humanizeError(error), variant: 'destructive' })
    }
  }

  async function submitDelete() {
    if (!deleteTarget) return
    try {
      await deleteStaff.mutateAsync(deleteTarget.id)
      toast({ title: 'Akun berhasil dihapus', description: `${deleteTarget.full_name} tidak lagi dapat masuk.` })
      setDeleteTarget(null)
    } catch (error) {
      toast({ title: 'Gagal menghapus akun', description: humanizeError(error), variant: 'destructive' })
    }
  }

  async function submitStaff() {
    if (!activeOutletId || name.trim().length < 2 || !/^\d{4}$/.test(pin)) {
      toast({ title: 'Lengkapi nama dan PIN 4 digit', variant: 'destructive' }); return
    }
    try {
      if (role === 'admin' && (!email.trim() || password.length < 8)) { toast({ title: 'Admin membutuhkan email dan password minimal 8 karakter', variant: 'destructive' }); return }
      await createStaff.mutateAsync({ full_name: name.trim(), role, outlet_id: activeOutletId, pin, email: role === 'admin' ? email.trim() : null, password: role === 'admin' ? password : null })
      toast({ title: 'Pengguna berhasil ditambahkan' }); setCreateOpen(false); setName(''); setEmail(''); setPassword(''); setPin(''); setRole('kasir')
    } catch (error) { toast({ title: 'Gagal menambah pengguna', description: humanizeError(error), variant: 'destructive' }) }
  }

  async function submitDevice() {
    if (!activeOutletId || !deviceEmail.includes('@') || devicePassword.length < 8) {
      toast({ title: 'Isi email valid dan password minimal 8 karakter', variant: 'destructive' }); return
    }
    try {
      await createDevice.mutateAsync({
        full_name: deviceName.trim() || 'Perangkat Pesanan & Dapur',
        email: deviceEmail.trim(),
        password: devicePassword,
        outlet_id: activeOutletId,
      })
      toast({ title: 'Akun perangkat berhasil dibuat', description: 'Gunakan email dan password ini pada layar Aktivasi Perangkat di aplikasi.' })
      setDeviceOpen(false); setDeviceEmail(''); setDevicePassword('')
    } catch (error) {
      toast({ title: 'Gagal membuat akun perangkat', description: humanizeError(error), variant: 'destructive' })
    }
  }

  if (!activeOutletId) return <NoOutlet />

  return (
    <div className="space-y-4">
      <PageHeader title="SDM" subtitle="Kelola pengguna outlet dan tinjau hak akses setiap peran.">
        <Button variant="outline" onClick={() => setDeviceOpen(true)}><Smartphone className="mr-2 h-4 w-4" />Akun Perangkat</Button>
        <Button onClick={() => setCreateOpen(true)}><Users className="mr-2 h-4 w-4" />Tambah pengguna</Button>
      </PageHeader>
      <div className="grid items-start gap-4 xl:grid-cols-[minmax(0,1fr)_360px]">
      <DataTable
        data={staff}
        loading={isLoading}
        getRowKey={(r) => r.id}
        emptyMessage="Belum ada staff terdaftar."
        columns={[
          { key: 'name', header: 'Pengguna', cell: (r) => <div className="flex items-center gap-3"><span className="flex h-9 w-9 items-center justify-center rounded-full bg-[#CCFBF1] font-semibold text-[#115E59]">{r.full_name.trim().charAt(0).toUpperCase()}</span><div><p className="font-medium">{r.full_name}</p><p className="text-xs text-muted-foreground">{r.login_email ?? 'Email tidak tersedia'}</p></div></div> },
          { key: 'role', header: 'Peran', cell: (r) => <Badge variant="outline">{ROLE_LABELS[r.role]}</Badge> },
          { key: 'login', header: 'Terakhir aktif', cell: (r) => r.last_login_at ? format(new Date(r.last_login_at), 'd MMM yyyy, HH:mm', { locale: id }) : 'Belum pernah' },
          { key: 'outlet', header: 'Outlet', cell: () => activeOutlet?.name ?? '—' },
          { key: 'status', header: 'Status', cell: (r) => <span className={r.is_active ? 'rounded-full bg-green-100 px-2.5 py-1 text-xs font-semibold text-green-800' : 'rounded-full bg-gray-200 px-2.5 py-1 text-xs font-semibold text-gray-700'}>{r.is_active ? 'Aktif' : 'Nonaktif'}</span> },
          {
            key: 'actions', header: 'Aksi', cell: (r) => {
              const isCurrentOwner = r.role === 'owner' && r.id === profile?.id
              const isProtectedOwner = r.role === 'owner' && !isCurrentOwner
              const canDelete = isOwner() && r.id !== profile?.id && r.role !== 'owner'

              if (isProtectedOwner) return <span className="text-xs text-muted-foreground">Akun utama</span>
              if (!isOwner() && r.role === 'admin') return <span className="text-xs text-muted-foreground">Dikelola owner</span>

              return <div className="flex justify-end gap-1">
                {!isCurrentOwner && <Button type="button" variant="ghost" size="sm" onClick={() => openEdit(r)}><Pencil className="mr-1.5 h-4 w-4" />Edit</Button>}
                {r.role === 'pelanggan'
                  ? <Button type="button" variant="ghost" size="sm" onClick={() => { setPasswordTarget(r); setNewPassword('') }}><LockKeyhole className="mr-1.5 h-4 w-4" />Password</Button>
                  : <Button type="button" variant="ghost" size="sm" onClick={() => { setPinTarget(r); setNewPin('') }}><KeyRound className="mr-1.5 h-4 w-4" />PIN</Button>}
                {canDelete && <Button type="button" variant="ghost" size="sm" className="text-destructive hover:text-destructive" onClick={() => setDeleteTarget(r)}><Trash2 className="mr-1.5 h-4 w-4" />Hapus</Button>}
              </div>
            },
          },
        ]}
      />
      <aside className="admin-card p-6">
        <h2 className="mb-2 text-lg font-bold">Peran dan hak akses</h2>
        <div className="divide-y">
        {[
          { title: 'Admin / Owner', icon: ShieldCheck, text: 'Akses penuh pengaturan, laporan, pengguna, dan operasional outlet.' },
          { title: 'Pelayan / petugas pembayaran', icon: UserRound, text: 'Kelola pesanan, verifikasi pembayaran manual, dan pelayanan meja.' },
          { title: 'Staf dapur', icon: ChefHat, text: 'Lihat antrean dapur dan perbarui status proses pesanan.' },
        ].map(({ title, icon: Icon, text }) => <section key={title} className="py-4 first:pt-2"><div className="flex items-center gap-2"><Icon className="h-4 w-4 text-[#0F766E]" /><h3 className="font-semibold">{title}</h3></div><p className="mt-1 text-sm leading-6 text-muted-foreground">{text}</p></section>)}
        </div>
      </aside>
      </div>
      <Dialog open={createOpen} onOpenChange={setCreateOpen}><DialogContent><DialogHeader><DialogTitle>Tambah pengguna</DialogTitle></DialogHeader><div className="space-y-4"><label className="block"><span className="mb-1.5 block text-sm font-medium">Nama lengkap</span><Input value={name} onChange={(e) => setName(e.target.value)} /></label><label className="block"><span className="mb-1.5 block text-sm font-medium">Peran</span><Select value={role} onValueChange={(value) => setRole(value as StaffRole)}><SelectTrigger><SelectValue /></SelectTrigger><SelectContent><SelectItem value="kasir">Pelayan / petugas pembayaran</SelectItem>{isOwner() && <SelectItem value="admin">Admin</SelectItem>}</SelectContent></Select></label><label className="block"><span className="mb-1.5 block text-sm font-medium">PIN 4 digit</span><Input value={pin} onChange={(e) => setPin(e.target.value.replace(/\D/g, '').slice(0, 4))} inputMode="numeric" maxLength={4} /></label>{role === 'admin' && <><label className="block"><span className="mb-1.5 block text-sm font-medium">Email akses web</span><Input type="email" value={email} onChange={(e) => setEmail(e.target.value)} /></label><label className="block"><span className="mb-1.5 block text-sm font-medium">Password akses web</span><Input type="password" value={password} onChange={(e) => setPassword(e.target.value)} /></label></>}<p className="text-xs text-muted-foreground">Pelayan masuk menggunakan PIN. Admin memakai email dan password untuk akses web.</p></div><DialogFooter><Button variant="outline" onClick={() => setCreateOpen(false)}>Batal</Button><Button onClick={() => void submitStaff()} disabled={createStaff.isPending}>{createStaff.isPending ? 'Menyimpan...' : 'Tambah pengguna'}</Button></DialogFooter></DialogContent></Dialog>
      <Dialog open={deviceOpen} onOpenChange={setDeviceOpen}>
        <DialogContent>
          <DialogHeader><DialogTitle>Akun Perangkat — {activeOutlet?.name ?? 'Outlet'}</DialogTitle></DialogHeader>
          <p className="text-sm text-muted-foreground">Akun ini dipakai satu kali untuk mengaktifkan aplikasi Pesanan QR & Dapur pada perangkat outlet.</p>
          <div className="space-y-4">
            <label className="block"><span className="mb-1.5 block text-sm font-medium">Nama perangkat</span><Input value={deviceName} onChange={(event) => setDeviceName(event.target.value)} /></label>
            <label className="block"><span className="mb-1.5 block text-sm font-medium">Email perangkat</span><Input type="email" placeholder="dapur@restoran.com" value={deviceEmail} onChange={(event) => setDeviceEmail(event.target.value)} /></label>
            <label className="block"><span className="mb-1.5 block text-sm font-medium">Password</span><Input type="password" placeholder="Minimal 8 karakter" value={devicePassword} onChange={(event) => setDevicePassword(event.target.value)} /></label>
          </div>
          <DialogFooter><Button variant="outline" onClick={() => setDeviceOpen(false)}>Batal</Button><Button onClick={() => void submitDevice()} disabled={createDevice.isPending}>{createDevice.isPending ? 'Membuat...' : 'Buat Akun Perangkat'}</Button></DialogFooter>
        </DialogContent>
      </Dialog>
      <Dialog open={!!editTarget} onOpenChange={(open) => { if (!open) setEditTarget(null) }}>
        <DialogContent>
          <DialogHeader><DialogTitle>Atur Pengguna</DialogTitle></DialogHeader>
          <div className="space-y-4">
            <label className="block"><span className="mb-1.5 block text-sm font-medium">Nama lengkap</span><Input value={editName} onChange={(event) => setEditName(event.target.value)} /></label>
            {editTarget?.role === 'pelanggan' ? <div className="rounded-lg border bg-muted/30 p-3"><p className="text-sm font-medium">Akun Perangkat</p><p className="mt-1 text-xs text-muted-foreground">Jenis akun perangkat tidak dapat diubah menjadi akun staf.</p></div> : <label className="block"><span className="mb-1.5 block text-sm font-medium">Peran</span><Select value={editRole} onValueChange={(value) => setEditRole(value as StaffRole)}><SelectTrigger><SelectValue /></SelectTrigger><SelectContent><SelectItem value="kasir">Pelayan / petugas pembayaran</SelectItem>{isOwner() && <SelectItem value="manajer">Manajer</SelectItem>}{isOwner() && <SelectItem value="admin">Admin</SelectItem>}</SelectContent></Select></label>}
            <label className="flex items-center justify-between rounded-lg border p-3"><span><span className="block text-sm font-medium">Akun aktif</span><span className="text-xs text-muted-foreground">Akun nonaktif tidak dapat masuk atau clock-in.</span></span><input type="checkbox" className="h-5 w-5 accent-primary" checked={editActive} onChange={(event) => setEditActive(event.target.checked)} /></label>
          </div>
          <DialogFooter><Button variant="outline" onClick={() => setEditTarget(null)}>Batal</Button><Button onClick={() => void submitEdit()} disabled={updateStaff.isPending}>{updateStaff.isPending ? 'Menyimpan...' : 'Simpan Perubahan'}</Button></DialogFooter>
        </DialogContent>
      </Dialog>
      <Dialog open={!!pinTarget} onOpenChange={(open) => { if (!open) { setPinTarget(null); setNewPin('') } }}>
        <DialogContent>
          <DialogHeader><DialogTitle>Atur PIN — {pinTarget?.full_name}</DialogTitle></DialogHeader>
          <div className="space-y-2"><label className="block"><span className="mb-1.5 block text-sm font-medium">PIN baru 4 digit</span><Input autoFocus value={newPin} onChange={(event) => setNewPin(event.target.value.replace(/\D/g, '').slice(0, 4))} inputMode="numeric" maxLength={4} /></label><p className="text-xs text-muted-foreground">PIN lama langsung tidak berlaku setelah perubahan disimpan.</p></div>
          <DialogFooter><Button variant="outline" onClick={() => { setPinTarget(null); setNewPin('') }}>Batal</Button><Button onClick={() => void submitPin()} disabled={setStaffPin.isPending}>{setStaffPin.isPending ? 'Menyimpan...' : 'Simpan PIN'}</Button></DialogFooter>
        </DialogContent>
      </Dialog>
      <Dialog open={!!passwordTarget} onOpenChange={(open) => { if (!open) { setPasswordTarget(null); setNewPassword('') } }}>
        <DialogContent>
          <DialogHeader><DialogTitle>Ubah Password — {passwordTarget?.full_name}</DialogTitle></DialogHeader>
          <div className="space-y-2"><label className="block"><span className="mb-1.5 block text-sm font-medium">Password baru</span><Input autoFocus type="password" value={newPassword} onChange={(event) => setNewPassword(event.target.value)} placeholder="Minimal 8 karakter" /></label><p className="text-xs text-muted-foreground">Perangkat harus masuk kembali menggunakan password baru.</p></div>
          <DialogFooter><Button variant="outline" onClick={() => { setPasswordTarget(null); setNewPassword('') }}>Batal</Button><Button onClick={() => void submitDevicePassword()} disabled={changeDevicePassword.isPending}>{changeDevicePassword.isPending ? 'Menyimpan...' : 'Simpan Password'}</Button></DialogFooter>
        </DialogContent>
      </Dialog>
      <Dialog open={!!deleteTarget} onOpenChange={(open) => { if (!open) setDeleteTarget(null) }}>
        <DialogContent>
          <DialogHeader><DialogTitle>Hapus akun?</DialogTitle></DialogHeader>
          <div className="space-y-2 text-sm text-muted-foreground">
            <p>Akun <strong className="text-foreground">{deleteTarget?.full_name}</strong> akan dihapus permanen.</p>
            <p>Pengguna tersebut tidak dapat lagi masuk ke sistem. Tindakan ini tidak dapat dibatalkan.</p>
          </div>
          <DialogFooter>
            <Button variant="outline" onClick={() => setDeleteTarget(null)}>Batal</Button>
            <Button variant="destructive" onClick={() => void submitDelete()} disabled={deleteStaff.isPending}>{deleteStaff.isPending ? 'Menghapus...' : 'Hapus akun'}</Button>
          </DialogFooter>
        </DialogContent>
      </Dialog>
    </div>
  )
}
