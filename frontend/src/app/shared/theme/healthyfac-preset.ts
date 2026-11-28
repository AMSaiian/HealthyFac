import { definePreset } from '@primeuix/themes';
import Lara from '@primeuix/themes/lara';

/**
 * The color token of each attachment type. Each type has one color, so the tags differ. The tag text is white, so each
 * shade must reach a 4.5:1 contrast with white.
 */
export const FILE_TYPE_TOKENS: Readonly<Record<string, string>> = {
  pdf: '{red.600}',
  docx: '{blue.600}',
  xlsx: '{green.700}',
  pptx: '{orange.700}',
  csv: '{teal.700}',
  txt: '{slate.500}',
  md: '{indigo.600}',
  png: '{violet.600}',
  jpg: '{fuchsia.600}',
  jpeg: '{pink.600}',
  gif: '{amber.700}',
  webp: '{cyan.700}',
};

/**
 * The color token of each chat link kind (a mention chip in the composer and in a sent message). Each kind has one
 * color, so the chips differ. The chip text is white, so each shade must reach a 4.5:1 contrast with white.
 */
export const CHAT_LINK_TOKENS: Readonly<Record<string, string>> = {
  machine: '{sky.700}',
  maintenanceCase: '{orange.700}',
  file: '{teal.700}',
  employee: '{violet.600}',
  workOrder: '{green.700}',
};

/**
 * The shades of the grid header cells: normal and hovered. A sorted header takes the same hover shade, through the
 * global variable `--p-header-cell-hover-background` (`styles.css`). The hover differs from the normal shade and from the
 * hover of the column filter button (`button.text.secondary`), so the button shade stays visible on a header.
 */
export const HEADER_CELL_SHADES = {
  background: 'light-dark({surface.50}, {surface.800})',
  hoverBackground: 'light-dark({surface.200}, {surface.600})',
} as const;

export const HealthyFacPreset = definePreset(Lara, {
  components: {
    button: {
      colorScheme: {
        light: { outlined: { danger: { hoverBackground: '{red.100}' } } },
        dark: { outlined: { danger: { hoverBackground: 'color-mix(in srgb, {red.400}, transparent 80%)' } } },
      },
    },
    datatable: {
      headerCell: {
        ...HEADER_CELL_SHADES,
        gap: '0.75rem',
      },
    },
    tag: {
      root: { fontSize: '{text.size.xs}', padding: '0.125rem 0.5rem' },
      colorScheme: {
        light: { secondary: { background: '{surface.200}', color: '{surface.600}' } },
        dark: { secondary: { background: '{surface.700}', color: '{surface.300}' } },
      },
    },
    tabs: {
      tablist: { borderWidth: '0 0 1px 0', background: '{content.background}' },
      tab: {
        borderWidth: '0 0 2px 0',
        margin: '0 0 -1px 0',
        background: '{content.background}',
        hoverBackground: '{content.background}',
        activeBackground: '{content.background}',
      },
      tabpanel: { padding: '0.75rem 0 0 0' },
    },
    divider: {
      horizontal: { margin: '0' },
      vertical: { margin: '0' },
    },
    badge: {
      sm: { minWidth: '0.875rem', height: '0.875rem', fontSize: '0.5625rem' },
    },
    overlaybadge: {
      root: { outline: { width: '1px' } },
    },
    datepicker: {
      panel: { padding: '0.5rem' },
      header: { padding: '0 0 0.375rem 0' },
      title: { fontSize: '0.875rem' },
      selectMonth: { padding: '0.25rem 0.375rem', fontSize: '0.875rem' },
      selectYear: { padding: '0.25rem 0.375rem', fontSize: '0.875rem' },
      dayView: { margin: '0.375rem 0 0 0' },
      weekDay: { padding: '0.25rem', fontSize: '0.75rem' },
      date: { width: '1.75rem', height: '1.75rem', padding: '0.25rem', fontSize: '0.875rem' },
    },
  },
  extend: {
    textSize: { xs: '0.6875rem' },
    fileType: FILE_TYPE_TOKENS,
    chatLink: CHAT_LINK_TOKENS,
    headerCell: { hoverBackground: HEADER_CELL_SHADES.hoverBackground },
    scheduleBoard: {
      headerBackground: 'light-dark({surface.50}, {surface.800})',
      stripeBackground: 'light-dark({surface.50}, {surface.900})',
      headerFontWeight: '700',
      borderColor: 'light-dark({content.border.color}, {surface.800})',
    },
    scheduleDay: {
      fits: 'light-dark({green.200}, {green.800})',
      tooShort: 'light-dark({amber.200}, {amber.800})',
      busy: 'light-dark({red.200}, {red.800})',
      dayOff: 'light-dark({surface.100}, {surface.800})',
    },
    backlogDrawer: {
      background: 'light-dark({surface.100}, {surface.800})',
      shadow: 'light-dark(rgb(0 0 0 / 0.25), rgb(0 0 0 / 0.6))',
    },
    scheduleBar: {
      pending: 'light-dark({sky.600}, {sky.400})',
      conflict: 'light-dark({red.600}, {red.400})',
      failed: 'light-dark({orange.600}, {orange.400})',
      overrun: 'light-dark({amber.500}, {amber.400})',
    },
    workOrderPriority: {
      low: '{sky.500}',
      medium: '{amber.500}',
      high: '{orange.600}',
      critical: '{rose.700}',
    },
    workOrderStatus: {
      backlog: '{slate.500}',
      staged: '{blue.500}',
      inProgress: '{primary.500}',
      blocked: '{red.500}',
      completed: '{green.500}',
      rejected: '{zinc.400}',
    },
  },
  semantic: {
    primary: {
      50: '#FDF5EF',
      100: '#FAE6D6',
      200: '#F4C9A8',
      300: '#EBA673',
      400: '#E0823F',
      500: '#D2691E',
      600: '#B5561A',
      700: '#934417',
      800: '#763716',
      900: '#602E15',
      950: '#35160A',
    },
    colorScheme: {
      light: {
        primary: {
          color: '{primary.600}',
          contrastColor: '#FFFFFF',
          hoverColor: '{primary.700}',
          activeColor: '{primary.800}',
        },
        surface: {
          0: '#FFFFFF',
          50: '{slate.50}',
          100: '{slate.100}',
          200: '{slate.200}',
          300: '{slate.300}',
          400: '{slate.400}',
          500: '{slate.500}',
          600: '{slate.600}',
          700: '{slate.700}',
          800: '{slate.800}',
          900: '{slate.900}',
          950: '{slate.950}',
        },
      },
      dark: {
        primary: {
          color: '{primary.400}',
          contrastColor: '{surface.950}',
          hoverColor: '{primary.300}',
          activeColor: '{primary.200}',
        },
        surface: {
          0: '#FFFFFF',
          50: '{zinc.50}',
          100: '{zinc.100}',
          200: '{zinc.200}',
          300: '{zinc.300}',
          400: '{zinc.400}',
          500: '{zinc.500}',
          600: '{zinc.600}',
          700: '{zinc.700}',
          800: '{zinc.800}',
          900: '{zinc.900}',
          950: '{zinc.950}',
        },
      },
    },
  },
});
