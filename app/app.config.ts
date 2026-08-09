export default defineAppConfig({
  ui: {
    colors: {
      primary: 'navy',
      neutral: 'zinc'
    },
    card: {
      slots: {
        root: 'rounded-xl shadow-sm shadow-black/[0.025] dark:shadow-black/10',
        header: 'p-4 sm:px-5',
        body: 'p-4 sm:p-5',
        footer: 'p-4 sm:px-5'
      }
    },
    button: {
      slots: {
        base: 'rounded-lg'
      }
    },
    input: {
      slots: {
        base: 'rounded-lg'
      }
    },
    select: {
      slots: {
        base: 'rounded-lg',
        content: 'rounded-xl'
      }
    },
    inputMenu: {
      slots: {
        base: 'rounded-lg',
        content: 'rounded-xl'
      }
    }
  }
})
