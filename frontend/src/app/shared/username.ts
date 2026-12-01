import { HttpClient } from '@angular/common/http';
import type { AbstractControl, AsyncValidatorFn, ValidationErrors, ValidatorFn } from '@angular/forms';
import { firstValueFrom, timer } from 'rxjs';

/** Igual que en la API: 3-20 caracteres, minúsculas, números, _ y . (sin empezar/terminar en . o _). */
export const USERNAME_RE = /^[a-z0-9_.]{3,20}$/;

export const normalizeUsername = (v: string) => v.trim().replace(/^@/, '').toLowerCase();

export function usernameFormat(required = false): ValidatorFn {
  return (c: AbstractControl): ValidationErrors | null => {
    const v = normalizeUsername(String(c.value ?? ''));
    if (!v) return required ? { required: true } : null;
    if (!USERNAME_RE.test(v) || /^[._]|[._]$|\.\./.test(v)) return { usernameFormat: true };
    return null;
  };
}

/** Comprueba en vivo que el nombre esté libre (con una pequeña espera mientras se escribe). */
export function usernameAvailable(http: HttpClient, current: () => string | null = () => null): AsyncValidatorFn {
  return async (c: AbstractControl): Promise<ValidationErrors | null> => {
    const v = normalizeUsername(String(c.value ?? ''));
    if (!v || v === current()) return null;
    await firstValueFrom(timer(300));
    try {
      const r = await firstValueFrom(http.get<{ available: boolean }>('/api/users/username-available', { params: { username: v } }));
      return r.available ? null : { usernameTaken: true };
    } catch {
      return null; // sin conexión: lo valida el servidor al guardar
    }
  };
}
