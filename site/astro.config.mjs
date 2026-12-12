import { defineDocsConfig } from '@elcoosp/docs-toolkit/config';

export default await defineDocsConfig({
  topics: true,
  site: 'https://elcoosp.github.io',
  domain: 'elcoosp.github.io/zsx',
  base: '/zsx',
  github: 'elcoosp/zsx',
  title: 'ZSX',
  logoPath: './src/assets/logo.svg',
  favicon: '/zsx/logo.svg',
  og: {
    fontFamily: 'Space Grotesk',
    monoFontFamily: 'JetBrains Mono',
    fonts: [
      {
        src: './node_modules/@fontsource/space-grotesk/files/space-grotesk-latin-400-normal.woff',
        family: 'Space Grotesk',
        role: 'sans',
      },
      {
        src: './node_modules/@fontsource/space-grotesk/files/space-grotesk-latin-700-normal.woff',
        family: 'Space Grotesk',
        role: 'sans',
      },
      {
        src: './node_modules/@fontsource/jetbrains-mono/files/jetbrains-mono-latin-400-normal.woff',
        family: 'JetBrains Mono',
        role: 'mono',
      },
      {
        src: './node_modules/@fontsource/jetbrains-mono/files/jetbrains-mono-latin-500-normal.woff',
        family: 'JetBrains Mono',
        role: 'mono',
      },
    ],
  },
  extraStarlight: {
    logo: {
      src: './src/assets/logo.svg',
      alt: 'ZSX',
    },
    head: [
      {
        tag: 'link',
        attrs: { rel: 'icon', type: 'image/svg+xml', href: '/zsx/logo.svg' },
      },
    ],
  },
  description:
    'Documentation for ZSX, a compile-time JSX-like markup language for Zig that turns .zsx files into plain Zig at build time.',
});
