import { Component, computed, input, signal } from '@angular/core';
import type { PieSlice } from './pie';

/** Arco de una porción (ángulos en radianes, 0 = arriba, sentido horario). */
function arc(cx: number, r: number, start: number, end: number): string {
  const p = (a: number) => `${(cx + r * Math.sin(a)).toFixed(2)} ${(cx - r * Math.cos(a)).toFixed(2)}`;
  const large = end - start > Math.PI ? 1 : 0;
  return `M ${cx} ${cx} L ${p(start)} A ${r} ${r} 0 ${large} 1 ${p(end)} Z`;
}

/**
 * Gráfica de pastel accesible: cada porción con su tooltip, y una leyenda con nombre, monto y
 * porcentaje (la identidad nunca depende solo del color). Paleta validada en claro y oscuro.
 */
@Component({
  selector: 'app-pie-chart',
  styles: `
    :host {
      display: grid; grid-template-columns: auto 1fr; gap: 16px; align-items: center;
      --surface: var(--mat-sys-surface);
      --s0: #257de0; --s1: #f47230; --s2: #00b894; --s3: #f2a600; --s4: #ee7fac; --s5: #008a17; --other: #8c8c8c;
    }
    @media (prefers-color-scheme: dark) {
      :host-context(html:not([data-theme='light'])) { --s0: #338ced; --s1: #e76624; --s2: #00a888; --s3: #d28e05; --s4: #e24d8b; --s5: #0aac23; --other: #7a7a7a; }
    }
    :host-context(html[data-theme='dark']) { --s0: #338ced; --s1: #e76624; --s2: #00a888; --s3: #d28e05; --s4: #e24d8b; --s5: #0aac23; --other: #7a7a7a; }
    @media (max-width: 420px) { :host { grid-template-columns: 1fr; justify-items: center; } }
    svg { display: block; }
    path, circle { stroke: var(--surface); stroke-width: 2; transition: opacity 0.15s; cursor: default; }
    .dim { opacity: 0.35; }
    ul { list-style: none; margin: 0; padding: 0; display: grid; gap: 6px; width: 100%; }
    li { display: grid; grid-template-columns: 12px 1fr auto; gap: 8px; align-items: baseline; font: var(--mat-sys-body-medium); }
    .sw { width: 12px; height: 12px; border-radius: 3px; align-self: center; }
    .label { color: var(--mat-sys-on-surface); overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
    .val { color: var(--mat-sys-on-surface-variant); font: var(--mat-sys-body-small); white-space: nowrap; }
  `,
  template: `
    <svg [attr.width]="size()" [attr.height]="size()" [attr.viewBox]="'0 0 ' + size() + ' ' + size()" role="img" [attr.aria-label]="label()">
      @if (shapes().length === 1) {
        <circle [attr.cx]="size() / 2" [attr.cy]="size() / 2" [attr.r]="size() / 2 - 2" [style.fill]="fill(shapes()[0].slice)">
          <title>{{ shapes()[0].slice.label }}: {{ format()(shapes()[0].slice.value) }} ({{ pct(shapes()[0].slice) }})</title>
        </circle>
      } @else {
        @for (s of shapes(); track s.slice.label; let i = $index) {
          <path [attr.d]="s.d" [style.fill]="fill(s.slice)" [class.dim]="hover() !== null && hover() !== i" (mouseenter)="hover.set(i)" (mouseleave)="hover.set(null)">
            <title>{{ s.slice.label }}: {{ format()(s.slice.value) }} ({{ pct(s.slice) }})</title>
          </path>
        }
      }
    </svg>
    <ul [attr.aria-label]="label()">
      @for (s of slices(); track s.label; let i = $index) {
        <li (mouseenter)="hover.set(i)" (mouseleave)="hover.set(null)" [attr.data-slice]="s.label">
          <span class="sw" [style.background]="fill(s)" aria-hidden="true"></span>
          <span class="label">{{ s.label }}</span>
          <span class="val">{{ format()(s.value) }} · {{ pct(s) }}</span>
        </li>
      }
    </ul>
  `,
})
export class PieChart {
  readonly slices = input.required<PieSlice[]>();
  readonly label = input.required<string>();
  readonly format = input<(v: number) => string>((v) => v.toLocaleString('es-PA'));
  readonly size = input(140);
  readonly hover = signal<number | null>(null);

  readonly shapes = computed(() => {
    const r = this.size() / 2 - 2;
    let a = 0;
    return this.slices().map((slice) => {
      const end = a + slice.share * Math.PI * 2;
      const d = arc(this.size() / 2, r, a, end);
      a = end;
      return { slice, d };
    });
  });

  fill(s: PieSlice) {
    return s.color === null ? 'var(--other)' : `var(--s${s.color})`;
  }

  pct(s: PieSlice) {
    return `${Math.round(s.share * 1000) / 10} %`;
  }
}
