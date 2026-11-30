import type { QuizQuestion } from '../article.model';

export const QUIZ_INVERSION: Record<string, QuizQuestion[]> = {
  'interes-compuesto': [
    { q: '¿Qué es el interés compuesto?', options: ['Ganar intereses sobre los intereses', 'Un interés fijo que nunca cambia', 'El interés de las tarjetas'], answer: 0, why: 'Cada año ganas sobre el capital más lo ganado antes.' },
    { q: 'Según la regla del 72, ¿en cuánto tiempo se duplica una inversión al 6 % anual?', options: ['Unos 6 años', 'Unos 12 años', 'Unos 24 años'], answer: 1, why: '72 ÷ 6 = 12 años.' },
    { q: '¿Cuál es el ingrediente principal del interés compuesto?', options: ['El tiempo', 'Ganar mucho dinero', 'Cambiar de inversión seguido'], answer: 0, why: 'Empezar temprano vale más que aportar más tarde.' },
  ],
  'cuentas-de-ahorro-y-plazo-fijo': [
    { q: '¿Qué ganas a cambio de inmovilizar el dinero en un plazo fijo?', options: ['Una tasa mayor', 'Disponibilidad inmediata', 'Una tarjeta de crédito'], answer: 0, why: 'Si retiras antes, suele haber penalidad.' },
    { q: '¿Qué es escalonar plazos fijos?', options: ['Abrir varios con vencimientos distintos', 'Renovar siempre el mismo', 'Mover el dinero de banco cada mes'], answer: 0, why: 'Así siempre tienes uno por vencer y ganas flexibilidad.' },
    { q: 'Te ofrecen rendimientos muy superiores a los de los bancos «sin riesgo». ¿Qué haces?', options: ['Invierto todo', 'Desconfío: rendimiento alto y riesgo bajo no van juntos', 'Pido la mitad del rendimiento'], answer: 1, why: 'Muchas estafas empiezan con esa promesa.' },
  ],
  'perfil-de-riesgo-y-diversificacion': [
    { q: 'Si vas a necesitar el dinero en menos de 3 años, ¿qué conviene priorizar?', options: ['Seguridad', 'Máximo rendimiento', 'Acciones individuales'], answer: 0, why: 'En plazos cortos no hay tiempo para recuperarse de una caída.' },
    { q: '¿Qué es diversificar?', options: ['No depender de una sola apuesta', 'Comprar solo acciones de una empresa conocida', 'Cambiar de inversión cada semana'], answer: 0, why: 'Se diversifica por tipo de activo, empresas, países y tiempo.' },
    { q: 'Decidiste 60/40 y después de un buen año quedaste en 75/25. ¿Qué es rebalancear?', options: ['Vender un poco de lo que subió y comprar lo otro hasta volver al 60/40', 'Comprar más de lo que subió', 'Venderlo todo'], answer: 0, why: 'Es una forma disciplinada de vender caro y comprar barato.' },
  ],
  'fondos-indexados-y-etf': [
    { q: '¿Qué hace un fondo indexado?', options: ['Copia un índice en lugar de elegir acciones', 'Invierte en una sola empresa', 'Garantiza ganancias'], answer: 0, why: 'Por eso suele tener costos bajos.' },
    { q: '¿Quién supervisa el mercado de valores en Panamá?', options: ['La Superintendencia del Mercado de Valores (SMV)', 'La APC', 'La Acodeco'], answer: 0, why: 'Verifica que tu intermediario tenga licencia de la SMV.' },
    { q: 'Un costo anual del 1 % en un fondo…', options: ['Es insignificante siempre', 'Parece poco pero en 20 años pesa mucho', 'Se cobra una sola vez'], answer: 1, why: 'Los costos también se componen con el tiempo.' },
  ],
  'jubilacion-css-y-ahorro-voluntario': [
    { q: '¿Por qué conviene complementar la pensión pública?', options: ['Suele reemplazar solo una parte de tu último salario', 'Porque no existe', 'Porque se paga en otra moneda'], answer: 0, why: 'La diferencia con tu nivel de vida la tienes que cubrir tú.' },
    { q: 'Para estimar el capital que necesitas, ¿por cuánto se multiplica la diferencia anual?', options: ['Por unos 10', 'Por unos 25', 'Por 100'], answer: 1, why: 'Equivale a retirar alrededor de un 4 % por año.' },
    { q: '¿Qué conviene verificar en la CSS?', options: ['Que tus cuotas estén bien registradas', 'Tu historial en la APC', 'Tus plazos fijos'], answer: 0, why: 'Los errores de un empleador son más fáciles de corregir a tiempo.' },
  ],
  'impuestos-basicos-panama': [
    { q: '¿Hasta qué ingreso anual una persona está exenta de ISR?', options: ['$11,000', '$50,000', '$5,850'], answer: 0, why: 'De $11,000 a $50,000 se paga 15 % sobre el excedente.' },
    { q: '¿Cuál es la tasa general del ITBMS?', options: ['7 %', '15 %', '25 %'], answer: 0, why: 'Algunos productos tienen tasas distintas.' },
    { q: 'Si eres asalariado, ¿quién retiene el impuesto?', options: ['Tu empleador', 'Tu banco', 'Nadie, lo pagas en diciembre'], answer: 0, why: 'El empleador lo retiene de tu salario.' },
  ],
  'inflacion-y-tasa-real-referente-argentina': [
    { q: 'Un plazo fijo al 4 % con inflación del 3 %, ¿cuánto gana en términos reales?', options: ['Cerca del 1 %', '7 %', '4 %'], answer: 0, why: 'La tasa real es lo que ganas por encima de la inflación.' },
    { q: 'Si la inflación es del 5 % y tu plazo fijo paga 4 %, ¿qué pasa?', options: ['Ganas poder de compra', 'Pierdes poder de compra aunque el saldo suba', 'No cambia nada'], answer: 1, why: 'Tu dinero compra menos que antes.' },
    { q: '¿Qué riesgo agrega una deuda en una moneda distinta a la de tus ingresos?', options: ['Ninguno', 'El riesgo cambiario', 'Menos intereses'], answer: 1, why: 'Si tu moneda se devalúa, la deuda pesa más.' },
  ],
  'antes-de-invertir': [
    { q: '¿Qué conviene resolver antes de invertir?', options: ['Deudas caras y fondo de emergencia', 'Comprar un carro', 'Abrir muchas cuentas'], answer: 0, why: 'Pagar deudas caras rinde más y sin riesgo.' },
    { q: 'Dinero que necesitarás en menos de 3 años, ¿dónde conviene?', options: ['En acciones', 'En opciones seguras como ahorro o plazo fijo', 'En cripto'], answer: 1, why: 'Las acciones pueden estar en baja justo cuando lo necesites.' },
    { q: '¿Por qué conviene invertir un monto fijo cada mes?', options: ['Evita intentar adivinar el mejor momento para entrar', 'Garantiza ganancias', 'Cobra menos impuestos'], answer: 0, why: 'Reduce el riesgo de entrar justo en un pico.' },
  ],
  'piramides-y-promesas-de-rendimiento': [
    { q: 'En una pirámide, ¿de dónde salen los «rendimientos»?', options: ['Del dinero de los nuevos participantes', 'De inversiones reales', 'De los bancos'], answer: 0, why: 'Cuando deja de entrar gente, se derrumba.' },
    { q: '¿Cuál es una señal de alerta?', options: ['Te pagan más por traer a otras personas', 'Te explican en qué se invierte', 'Tiene licencia de la SMV'], answer: 0, why: 'Depender de reclutar gente es típico de los esquemas piramidales.' },
    { q: '¿Dónde puedes verificar a una empresa de inversión?', options: ['En el registro de la SMV', 'En sus redes sociales', 'Preguntando a quien te la recomendó'], answer: 0, why: 'La licencia de la SMV es obligatoria para intermediar valores.' },
  ],
  'bonos-y-renta-fija': [
    { q: '¿Qué es un bono?', options: ['Un préstamo que le haces a un gobierno o empresa', 'Una acción de una empresa', 'Un seguro de vida'], answer: 0, why: 'Te pagan intereses y al final te devuelven el capital.' },
    { q: 'Si las tasas del mercado suben, ¿qué pasa con el precio de tu bono?', options: ['Baja', 'Sube', 'No cambia nunca'], answer: 0, why: 'Precio y tasa se mueven en direcciones opuestas.' },
    { q: 'Un bono con rendimiento mucho mayor que otros similares suele indicar…', options: ['Más riesgo de que el emisor no pague', 'Una ganga sin riesgo', 'Que es del Estado'], answer: 0, why: 'El mercado exige más rendimiento a quien es más riesgoso.' },
  ],
  'cripto-y-stablecoins': [
    { q: '¿Qué busca una stablecoin como USDT o USDC?', options: ['Valer siempre un dólar', 'Duplicar su valor cada año', 'Reemplazar al banco central'], answer: 0, why: 'Depende de las reservas y del cumplimiento de su emisor.' },
    { q: '¿Las stablecoins son un depósito bancario?', options: ['Sí', 'No: dependen del emisor y la plataforma', 'Solo en Panamá'], answer: 1, why: 'No tienen seguro de depósitos como los bancos.' },
    { q: 'Si decides invertir en cripto, ¿qué parte de tus inversiones conviene?', options: ['Una parte pequeña que podrías perder', 'Todo tu fondo de emergencia', 'La mitad de tu sueldo'], answer: 0, why: 'Caídas de más del 50 % ya han pasado varias veces.' },
  ],
  'bienes-raices-como-inversion': [
    { q: 'Un apartamento de $150,000 alquilado a $900 al mes, ¿qué rentabilidad bruta tiene?', options: ['7.2 %', '0.6 %', '12 %'], answer: 0, why: '$10,800 al año ÷ $150,000 = 7.2 % bruto.' },
    { q: '¿Qué rentabilidad es la que importa?', options: ['La neta, después de costos', 'La bruta', 'La del vendedor'], answer: 0, why: 'Mantenimiento, reparaciones y meses vacíos reducen el rendimiento.' },
    { q: '¿Qué desventaja tienen los inmuebles frente a un fondo?', options: ['Son poco líquidos: venderlos puede tardar meses', 'No generan ingresos', 'No se pueden alquilar'], answer: 0, why: 'Además concentran tu patrimonio en un solo activo.' },
  ],
};
