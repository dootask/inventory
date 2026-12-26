import { useEffect, useState } from 'react'
import { X } from 'lucide-react'
import { createSkuApi, updateSkuApi } from '@/lib/api'
import { useBackLayer } from '@/lib/back-intercept'
import { showToast } from '@/lib/dootask'
import { useLocale } from '@/lib/i18n'
import { useAnimatedPresence } from '@/lib/use-animated-presence'
import type { Sku } from '@/lib/types'

interface SkuFormModalProps {
  open: boolean
  editing: Sku | null
  onClose: () => void
  onSaved: () => void
}

export function SkuFormModal({
  open,
  editing,
  onClose,
  onSaved,
}: SkuFormModalProps) {
  const { t } = useLocale()
  const { rendered, state } = useAnimatedPresence(open, 180)
  useBackLayer(open, onClose)

  const [skuCode, setSkuCode] = useState('')
  const [name, setName] = useState('')
  const [spec, setSpec] = useState('')
  const [category, setCategory] = useState('电子设备')
  const [unit, setUnit] = useState('件')
  const [minStock, setMinStock] = useState('10')
  const [maxStock, setMaxStock] = useState('100')
  const [refPurchasePrice, setRefPurchasePrice] = useState('0')
  const [refSalePrice, setRefSalePrice] = useState('0')
  const [barcode, setBarcode] = useState('')
  const [remark, setRemark] = useState('')
  const [saving, setSaving] = useState(false)

  useEffect(() => {
    if (!open) return
    if (editing) {
      setSkuCode(editing.skuCode)
      setName(editing.name)
      setSpec(editing.spec)
      setCategory(editing.category)
      setUnit(editing.unit)
      setMinStock(String(editing.minStock))
      setMaxStock(String(editing.maxStock))
      setRefPurchasePrice(String(editing.refPurchasePrice))
      setRefSalePrice(String(editing.refSalePrice))
      setBarcode(editing.barcode)
      setRemark(editing.remark)
    } else {
      setSkuCode('')
      setName('')
      setSpec('')
      setCategory('电子设备')
      setUnit('件')
      setMinStock('10')
      setMaxStock('100')
      setRefPurchasePrice('0')
      setRefSalePrice('0')
      setBarcode('')
      setRemark('')
    }
  }, [open, editing])

  if (!rendered) return null

  async function handleSubmit(e: React.FormEvent) {
    e.preventDefault()
    if (!skuCode.trim() || !name.trim()) {
      await showToast('warning', '请填写 SKU 编码与商品名称')
      return
    }
    setSaving(true)
    try {
      const payload = {
        skuCode: skuCode.trim(),
        name: name.trim(),
        spec: spec.trim(),
        category: category.trim() || '未分类',
        unit: unit.trim() || '件',
        minStock: Math.max(0, Number(minStock) || 0),
        maxStock: Math.max(0, Number(maxStock) || 0),
        refPurchasePrice: Math.max(0, Number(refPurchasePrice) || 0),
        refSalePrice: Math.max(0, Number(refSalePrice) || 0),
        barcode: barcode.trim(),
        remark: remark.trim(),
      }
      if (editing) {
        await updateSkuApi(editing.id, payload)
        await showToast('success', '商品 SKU 已更新')
      } else {
        await createSkuApi(payload)
        await showToast('success', '商品 SKU 创建成功')
      }
      onSaved()
      onClose()
    } catch (err) {
      await showToast('error', (err as Error).message)
    } finally {
      setSaving(false)
    }
  }

  return (
    <div className="fixed inset-0 z-50 flex items-center justify-center p-4">
      <div
        data-state={state}
        onClick={onClose}
        className="inv-backdrop fixed inset-0 bg-[var(--mask)]"
      />
      <div
        role="dialog"
        aria-modal="true"
        data-state={state}
        className="inv-modal-panel relative z-10 flex max-h-[88vh] w-full max-w-lg flex-col overflow-hidden rounded-2xl bg-[var(--block)]"
        style={{ boxShadow: 'var(--overlay-shadow)' }}
      >
        <div className="flex items-center justify-between border-b border-[var(--separator)] px-5 py-3.5">
          <h3 className="text-sm font-semibold text-[var(--text)]">
            {editing ? '编辑商品 SKU' : t('newSku')}
          </h3>
          <button
            type="button"
            onClick={onClose}
            className="inline-flex h-7 w-7 items-center justify-center rounded-lg text-[var(--text-2)] inv-hover-fill"
          >
            <X className="h-4 w-4" />
          </button>
        </div>

        <form onSubmit={handleSubmit} className="flex-1 space-y-3 overflow-y-auto p-5">
          <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
            <div>
              <label className="mb-1 block text-xs font-medium text-[var(--text-2)]">
                {t('skuCode')} *
              </label>
              <input
                type="text"
                value={skuCode}
                onChange={(e) => setSkuCode(e.target.value)}
                placeholder="例如 SKU-NB-16"
                className="inv-input font-mono"
                required
              />
            </div>
            <div>
              <label className="mb-1 block text-xs font-medium text-[var(--text-2)]">
                {t('skuName')} *
              </label>
              <input
                type="text"
                value={name}
                onChange={(e) => setName(e.target.value)}
                placeholder="商品全称"
                className="inv-input"
                required
              />
            </div>
          </div>

          <div className="grid grid-cols-1 gap-3 sm:grid-cols-3">
            <div className="sm:col-span-2">
              <label className="mb-1 block text-xs font-medium text-[var(--text-2)]">
                {t('spec')}
              </label>
              <input
                type="text"
                value={spec}
                onChange={(e) => setSpec(e.target.value)}
                placeholder="规格型号 / 颜色 / 尺寸"
                className="inv-input"
              />
            </div>
            <div>
              <label className="mb-1 block text-xs font-medium text-[var(--text-2)]">
                {t('unit')}
              </label>
              <input
                type="text"
                value={unit}
                onChange={(e) => setUnit(e.target.value)}
                placeholder="台 / 件 / 箱"
                className="inv-input"
              />
            </div>
          </div>

          <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
            <div>
              <label className="mb-1 block text-xs font-medium text-[var(--text-2)]">
                {t('category')}
              </label>
              <input
                type="text"
                value={category}
                onChange={(e) => setCategory(e.target.value)}
                placeholder="电子设备 / 办公耗材 / 工业备件"
                className="inv-input"
              />
            </div>
            <div>
              <label className="mb-1 block text-xs font-medium text-[var(--text-2)]">
                {t('barcode')}
              </label>
              <input
                type="text"
                value={barcode}
                onChange={(e) => setBarcode(e.target.value)}
                placeholder="留空默认与 SKU 编码一致"
                className="inv-input font-mono"
              />
            </div>
          </div>

          <div className="grid grid-cols-2 gap-3 sm:grid-cols-4">
            <div>
              <label className="mb-1 block text-xs font-medium text-[var(--text-2)]">
                {t('minStock')}
              </label>
              <input
                type="number"
                step="any"
                min="0"
                value={minStock}
                onChange={(e) => setMinStock(e.target.value)}
                className="inv-input tabular-nums"
              />
            </div>
            <div>
              <label className="mb-1 block text-xs font-medium text-[var(--text-2)]">
                {t('maxStock')}
              </label>
              <input
                type="number"
                step="any"
                min="0"
                value={maxStock}
                onChange={(e) => setMaxStock(e.target.value)}
                className="inv-input tabular-nums"
              />
            </div>
            <div>
              <label className="mb-1 block text-xs font-medium text-[var(--text-2)]">
                {t('refPurchasePrice')}
              </label>
              <input
                type="number"
                step="any"
                min="0"
                value={refPurchasePrice}
                onChange={(e) => setRefPurchasePrice(e.target.value)}
                className="inv-input tabular-nums"
              />
            </div>
            <div>
              <label className="mb-1 block text-xs font-medium text-[var(--text-2)]">
                {t('refSalePrice')}
              </label>
              <input
                type="number"
                step="any"
                min="0"
                value={refSalePrice}
                onChange={(e) => setRefSalePrice(e.target.value)}
                className="inv-input tabular-nums"
              />
            </div>
          </div>

          <div>
            <label className="mb-1 block text-xs font-medium text-[var(--text-2)]">
              {t('remark')}
            </label>
            <textarea
              value={remark}
              onChange={(e) => setRemark(e.target.value)}
              placeholder="货位提示、采购周期或质保说明..."
              className="inv-textarea"
            />
          </div>

          <div className="flex items-center justify-end gap-2 pt-2">
            <button
              type="button"
              onClick={onClose}
              className="h-9 rounded-full bg-[var(--fill-button)] px-4 text-xs font-medium text-[var(--text)] transition inv-hover-fill"
            >
              {t('cancel')}
            </button>
            <button
              type="submit"
              disabled={saving}
              className="h-9 rounded-full bg-[var(--brand)] px-5 text-xs font-medium text-white transition inv-hover-primary disabled:opacity-50"
            >
              {saving ? t('saving') : t('save')}
            </button>
          </div>
        </form>
      </div>
    </div>
  )
}
