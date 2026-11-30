import { Component, computed, effect, inject, input, signal, untracked } from '@angular/core';
import { MatButtonModule } from '@angular/material/button';
import { MatIconModule } from '@angular/material/icon';
import { TranslocoDirective } from '@jsverse/transloco';
import type { QuizQuestion } from './article.model';
import { LearningProgress } from './learning-progress.service';

/** Orden aleatorio de las opciones (cada intento las mezcla de nuevo). */
export function shuffledOrder(n: number, random = Math.random): number[] {
  const order = [...Array(n).keys()];
  for (let i = n - 1; i > 0; i--) {
    const j = Math.floor(random() * (i + 1));
    [order[i], order[j]] = [order[j], order[i]];
  }
  return order;
}

/** Aprobado solo si acertó todas. */
export const quizPassed = (questions: QuizQuestion[], picks: (number | null)[]) => questions.length > 0 && questions.every((q, i) => picks[i] === q.answer);

@Component({
  selector: 'app-article-quiz',
  imports: [TranslocoDirective, MatButtonModule, MatIconModule],
  styles: `
    :host { display: block; margin-top: 32px; padding: 20px; border-radius: 20px; background: var(--mat-sys-surface-container-low); }
    h3 { margin: 0 0 4px; }
    .lead { margin: 0 0 16px; color: var(--mat-sys-on-surface-variant); }
    fieldset { border: 0; margin: 0 0 16px; padding: 0; }
    legend { font: var(--mat-sys-title-small); margin-bottom: 8px; }
    label {
      display: flex; gap: 10px; align-items: flex-start; padding: 10px 12px; margin-bottom: 6px; border-radius: 12px; cursor: pointer;
      border: 1px solid var(--mat-sys-outline-variant); background: var(--mat-sys-surface);
      input { margin-top: 3px; accent-color: var(--mat-sys-primary); }
      &.right { border-color: var(--mat-sys-primary); background: var(--mat-sys-primary-container); color: var(--mat-sys-on-primary-container); }
      &.wrong { border-color: var(--mat-sys-error); background: var(--mat-sys-error-container); color: var(--mat-sys-on-error-container); }
    }
    .why { margin: 4px 0 0; font: var(--mat-sys-body-small); color: var(--mat-sys-on-surface-variant); }
    .result { display: flex; gap: 8px; align-items: center; margin: 0 0 12px; font: var(--mat-sys-title-small); }
    .result.ok { color: var(--mat-sys-primary); }
    .result.ko { color: var(--mat-sys-error); }
    .done { display: flex; gap: 8px; align-items: center; margin: 0 0 12px; color: var(--mat-sys-primary); }
  `,
  template: `
    <ng-container *transloco="let t; prefix: 'learn.quiz'">
      <h3>{{ t('title') }}</h3>
      <p class="lead">{{ t('lead', { n: questions().length }) }}</p>
      @if (alreadyDone() && !submitted()) {
        <p class="done" data-testid="quiz-already-done"><mat-icon fontSet="material-symbols-outlined" aria-hidden="true">verified</mat-icon>{{ t('alreadyDone') }}</p>
      }
      <form (submit)="$event.preventDefault(); submit()">
        @for (q of questions(); track $index; let qi = $index) {
          <fieldset [attr.data-question]="qi">
            <legend>{{ qi + 1 }}. {{ q.q }}</legend>
            @for (oi of orders()[qi]; track oi) {
              <label [class.right]="submitted() && oi === q.answer" [class.wrong]="submitted() && picks()[qi] === oi && oi !== q.answer">
                <input type="radio" [name]="'q' + qi" [checked]="picks()[qi] === oi" [disabled]="submitted()" (change)="pick(qi, oi)" />
                <span>{{ q.options[oi] }}</span>
              </label>
            }
            @if (submitted()) { <p class="why">{{ q.why }}</p> }
          </fieldset>
        }
        @if (submitted()) {
          @if (passed()) {
            <p class="result ok" role="status" data-testid="quiz-passed"><mat-icon fontSet="material-symbols-outlined" aria-hidden="true">celebration</mat-icon>{{ t('passed') }}</p>
          } @else {
            <p class="result ko" role="status" data-testid="quiz-failed">{{ t('failed', { right: rightCount(), n: questions().length }) }}</p>
            <button mat-stroked-button type="button" (click)="retry()" data-testid="quiz-retry">{{ t('retry') }}</button>
          }
        } @else {
          <button mat-flat-button type="submit" [disabled]="!allAnswered()" data-testid="quiz-submit">{{ t('check') }}</button>
        }
      </form>
    </ng-container>
  `,
})
export class ArticleQuiz {
  readonly slug = input.required<string>();
  readonly questions = input.required<QuizQuestion[]>();
  private readonly progress = inject(LearningProgress);

  private readonly attempt = signal(0);
  readonly orders = computed(() => (this.attempt(), this.questions().map((q) => shuffledOrder(q.options.length))));
  readonly picks = signal<(number | null)[]>([]);
  readonly submitted = signal(false);
  readonly alreadyDone = computed(() => this.progress.isCompleted(this.slug()));
  readonly allAnswered = computed(() => this.questions().every((_, i) => this.picks()[i] != null));
  readonly passed = computed(() => quizPassed(this.questions(), this.picks()));
  readonly rightCount = computed(() => this.questions().filter((q, i) => this.picks()[i] === q.answer).length);

  constructor() {
    // Al pasar a otro artículo (el componente se reutiliza), el quiz empieza de cero
    effect(() => {
      this.slug();
      untracked(() => this.retry());
    });
  }

  pick(question: number, option: number) {
    this.picks.update((p) => {
      const next = [...p];
      next[question] = option;
      return next;
    });
  }

  async submit() {
    if (!this.allAnswered()) return;
    this.submitted.set(true);
    if (this.passed()) await this.progress.complete(this.slug());
  }

  retry() {
    this.picks.set([]);
    this.submitted.set(false);
    this.attempt.update((n) => n + 1);
  }
}
