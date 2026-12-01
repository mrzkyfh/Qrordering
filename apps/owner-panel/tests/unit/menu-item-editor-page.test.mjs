import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'
import test from 'node:test'

const [router, menuManager, editor, categoryManager] = await Promise.all([
  readFile(new URL('../../src/router/index.tsx', import.meta.url), 'utf8'),
  readFile(new URL('../../src/pages/admin/MenuManager.tsx', import.meta.url), 'utf8'),
  readFile(new URL('../../src/pages/admin/MenuItemEditor.tsx', import.meta.url), 'utf8'),
  readFile(new URL('../../src/pages/admin/CategoryManager.tsx', import.meta.url), 'utf8'),
])

test('tambah dan edit produk menggunakan halaman khusus, kategori berada di halaman tersendiri', () => {
  assert.match(router, /path: 'admin\/menu\/new'/)
  assert.match(router, /path: 'admin\/menu\/:menuItemId\/edit'/)
  assert.match(menuManager, /navigate\('\/admin\/menu\/new'\)/)
  assert.match(menuManager, /navigate\(`\/admin\/menu\/\$\{item\.id\}\/edit`\)/)
  assert.match(menuManager, /title="Menu dan stok"/)
  assert.match(menuManager, /breadcrumb="Produk \/ Menu dan stok"/)
  assert.match(menuManager, /<table/)
  assert.match(categoryManager, /<CategoryForm/)
  assert.match(editor, /<MenuItemForm/)
  assert.match(editor, /max-w-4xl/)
})
