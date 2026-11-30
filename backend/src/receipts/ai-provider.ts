/** Proveedores de IA para extraer comprobantes y cómo se elige el activo (funciones puras). */
export type AiProvider = 'anthropic' | 'openrouter';
export type AiProviderChoice = 'auto' | AiProvider;

export interface AiKeys {
  anthropic: string;
  openrouter: string;
}

/** Qué proveedor usar (null = extracción desactivada). auto: Anthropic si hay su clave, si no OpenRouter. */
export function resolveProvider(choice: AiProviderChoice, keys: AiKeys): AiProvider | null {
  if (choice !== 'auto') return keys[choice] ? choice : null;
  if (keys.anthropic) return 'anthropic';
  if (keys.openrouter) return 'openrouter';
  return null;
}

export interface AiSettings {
  provider: AiProvider | null;
  model: string | null;
}

/** Proveedor y modelo activos según las variables de entorno. */
export function aiSettings(env: {
  AI_PROVIDER: AiProviderChoice;
  ANTHROPIC_API_KEY: string;
  OPENROUTER_API_KEY: string;
  EXTRACTION_MODEL: string;
  OPENROUTER_MODEL: string;
}): AiSettings {
  const provider = resolveProvider(env.AI_PROVIDER, { anthropic: env.ANTHROPIC_API_KEY, openrouter: env.OPENROUTER_API_KEY });
  const model = provider === 'openrouter' ? env.OPENROUTER_MODEL : provider === 'anthropic' ? env.EXTRACTION_MODEL : null;
  return { provider, model };
}
