import { LazyConfirmDialog } from '#components'

export interface ConfirmDialogOptions {
  title: string
  description?: string
  confirmLabel?: string
  cancelLabel?: string
  color?: 'error' | 'primary' | 'neutral' | 'warning' | 'success'
}

/** Diálogo de confirmação Nuxt UI (substitui window.confirm). */
export function useConfirmDialog() {
  const overlay = useOverlay()

  return (options: ConfirmDialogOptions): Promise<boolean> => {
    const modal = overlay.create(LazyConfirmDialog, {
      destroyOnClose: true,
      props: {
        confirmLabel: 'Excluir',
        cancelLabel: 'Cancelar',
        color: 'error',
        ...options
      }
    })

    return modal.open() as Promise<boolean>
  }
}
