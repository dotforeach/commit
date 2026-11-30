import type { QuizQuestion } from '../article.model';

export const QUIZ_PERSONAL: Record<string, QuizQuestion[]> = {
  'presupuesto-50-30-20': [
    { q: 'En la regla 50/30/20, ¿qué va al 20 %?', options: ['Tu futuro: ahorro, fondo de emergencia y pagos extra de deudas', 'Salidas y gustos', 'Alquiler y servicios'], answer: 0, why: 'El 20 % es para tu futuro; el 50 % para necesidades y el 30 % para gustos.' },
    { q: 'Con un ingreso neto de $1,200, ¿cuánto iría a necesidades?', options: ['$240', '$360', '$600'], answer: 2, why: 'El 50 % de $1,200 son $600.' },
    { q: 'Si tus necesidades se comen el 70 % del ingreso, ¿qué recomienda el artículo?', options: ['Abandonar el presupuesto', 'Saberlo y moverte de a poco: ahorrar un 5 % y subir de a un punto', 'Pedir un préstamo para equilibrar'], answer: 1, why: 'Lo importante es conocer tu punto de partida y mejorar gradualmente.' },
  ],
  'registrar-gastos-y-gastos-hormiga': [
    { q: '¿Qué es un gasto hormiga?', options: ['Un gasto grande e inesperado', 'Una compra chica y frecuente que casi no se siente', 'Un pago de deuda atrasado'], answer: 1, why: 'Son gastos pequeños y repetidos que, sumados, pesan mucho en el año.' },
    { q: 'Un café de $3 cinco días por semana, ¿cuánto suma aproximadamente al año?', options: ['Unos $150', 'Unos $400', 'Casi $800'], answer: 2, why: 'Son unos $65 al mes, casi $800 al año.' },
    { q: '¿Cuántas categorías de gasto recomienda usar el artículo?', options: ['Entre 8 y 12', 'Más de 30, para ser preciso', 'Una sola'], answer: 0, why: 'Pocas categorías se sostienen en el tiempo; demasiadas cansan.' },
  ],
  'fondo-de-emergencia': [
    { q: '¿Cuál es el objetivo habitual de un fondo de emergencia?', options: ['Una semana de gastos', 'De 3 a 6 meses de gastos esenciales', 'Dos años de sueldo'], answer: 1, why: 'De 3 a 6 meses cubre la mayoría de los imprevistos; con ingresos variables, más.' },
    { q: '¿Dónde conviene guardarlo?', options: ['En acciones, para que crezca', 'En una cuenta de ahorros separada y disponible', 'En efectivo en casa'], answer: 1, why: 'Tiene que estar disponible rápido y no perder valor justo cuando lo necesitas.' },
    { q: '¿Cuál de estas situaciones es una emergencia?', options: ['Las rebajas de fin de año', 'Un celular nuevo', 'Una reparación urgente del carro que usas para trabajar'], answer: 2, why: 'Una emergencia es necesaria, urgente e inesperada.' },
  ],
  'decimo-tercer-mes': [
    { q: '¿En qué meses se paga el décimo tercer mes en Panamá?', options: ['Abril, agosto y diciembre', 'Solo en diciembre', 'Enero, mayo y septiembre'], answer: 0, why: 'Se paga en tres partes: abril, agosto y diciembre.' },
    { q: 'Si tienes deudas caras, ¿qué sugiere el artículo hacer con el décimo?', options: ['Gastarlo todo en regalos', 'Destinar una buena parte a cancelarlas', 'Usarlo de abono para otra deuda nueva'], answer: 1, why: 'Cancelar deudas caras es la inversión con el retorno más seguro.' },
    { q: '¿Qué señal indica que necesitas el décimo para cubrir gastos fijos?', options: ['Que tu presupuesto mensual no cierra', 'Que estás ahorrando de más', 'Nada, es normal'], answer: 0, why: 'El décimo debería darte margen, no tapar un presupuesto que no alcanza.' },
  ],
  'pagate-primero-y-metas': [
    { q: '¿Qué significa «págate primero»?', options: ['Pagar primero tus deudas', 'Separar tu ahorro apenas cobras y vivir con el resto', 'Darte un gusto el día de cobro'], answer: 1, why: 'Ahorrar lo que sobra casi nunca funciona: se invierte el orden.' },
    { q: 'Para juntar $3,000 en 18 meses, ¿cuánto necesitas ahorrar por mes, aproximadamente?', options: ['$100', '$167', '$300'], answer: 1, why: '$3,000 ÷ 18 meses ≈ $167.' },
    { q: '¿Qué hace que una meta de ahorro sea concreta?', options: ['Tener nombre, monto y fecha', 'Ser lo más ambiciosa posible', 'No contarle a nadie'], answer: 0, why: 'Con nombre, monto y fecha puedes calcular el aporte mensual y medir el avance.' },
  ],
  'presupuesto-base-cero-ingresos-variables': [
    { q: 'En el presupuesto base cero, ingresos menos asignaciones da…', options: ['Siempre un número positivo', 'Exactamente cero: cada dólar tiene un destino', 'Lo que sobre a fin de mes'], answer: 1, why: 'Hasta el ahorro está asignado; no significa gastarlo todo.' },
    { q: 'Si cobras distinto cada mes, ¿con qué ingreso conviene presupuestar?', options: ['Con el de un mes flojo de los últimos 12', 'Con el mejor mes del año', 'Con el promedio de los meses buenos'], answer: 0, why: 'Ese «sueldo base» te protege en los meses malos.' },
    { q: '¿Qué hacer con lo que entra por encima del sueldo base?', options: ['Gastarlo en el momento', 'Llevarlo a un colchón para pagarte los meses flojos', 'Dejarlo en la cuenta del día a día'], answer: 1, why: 'Esa cuenta niveladora suaviza los altibajos de ingreso.' },
  ],
  'entiende-tu-talonario': [
    { q: '¿Qué porcentaje del salario se descuenta para el Seguro Social?', options: ['1.25 %', '9.75 %', '15 %'], answer: 1, why: 'La CSS descuenta 9.75 %; el Seguro Educativo, 1.25 %.' },
    { q: '¿Cuándo te descuentan impuesto sobre la renta?', options: ['Siempre, desde el primer dólar', 'Si tu ingreso anual, con el décimo, supera $11,000', 'Solo si eres independiente'], answer: 1, why: 'Hasta $11,000 al año está exento.' },
    { q: '¿Qué es el salario neto?', options: ['El que dice el contrato', 'Lo que llega a tu cuenta después de los descuentos', 'El salario más el décimo'], answer: 1, why: 'Es el número real con el que conviene presupuestar.' },
  ],
  'compras-impulsivas-regla-48-horas': [
    { q: '¿En qué consiste la regla de las 48 horas?', options: ['Devolver lo comprado en 48 horas', 'Esperar dos días antes de una compra no planeada', 'Comprar solo los fines de semana'], answer: 1, why: 'Si después de dos días la sigues queriendo y cabe en tu presupuesto, adelante.' },
    { q: '¿Por qué conviene no guardar la tarjeta en apps y navegadores?', options: ['Por seguridad solamente', 'El paso extra te da tiempo de pensar la compra', 'Porque cobran más caro'], answer: 1, why: 'Quitar facilidad frena las compras por impulso.' },
    { q: 'Según el artículo, ¿qué funciona mejor que prohibirte todo?', options: ['Un monto mensual para gustos', 'Cancelar la tarjeta de débito', 'Comprar solo en efectivo'], answer: 0, why: 'Un presupuesto para gustos es sostenible; prohibirlo todo termina en desbordes.' },
  ],
  'elegir-cuenta-bancaria': [
    { q: '¿Para qué suele usarse la cuenta de ahorros?', options: ['Para emitir cheques', 'Para guardar el fondo de emergencia, ganando algo de interés', 'Para pagar la tarjeta'], answer: 1, why: 'La de ahorros paga interés y te separa ese dinero del día a día.' },
    { q: '¿Cuál de estas es una forma de evitar cargos?', options: ['Usar cajeros de otros bancos', 'Mantener el saldo mínimo o elegir una cuenta sin él', 'Tener muchas cuentas sin uso'], answer: 1, why: 'El cargo por manejo suele aplicarse si no mantienes el saldo mínimo.' },
    { q: '¿Quién supervisa a los bancos en Panamá?', options: ['La Superintendencia de Bancos', 'La Acodeco', 'La DGI'], answer: 0, why: 'La Superintendencia de Bancos supervisa a los bancos y sus tarifas.' },
  ],
  'estafas-financieras-comunes': [
    { q: 'Un supuesto empleado del banco te pide el código que te llegó por SMS. ¿Qué haces?', options: ['Se lo das, es del banco', 'No se lo das: el banco nunca pide códigos', 'Se lo das solo si sabe tu nombre'], answer: 1, why: 'Ningún banco legítimo pide contraseñas, PIN ni códigos.' },
    { q: 'Te «pagan» una venta con una captura de transferencia. ¿Qué haces antes de entregar?', options: ['Confirmar el pago en tu propia app o banca', 'Entregar, la captura es prueba suficiente', 'Pedir otra captura'], answer: 0, why: 'Las capturas se pueden falsificar; solo vale lo que ves en tu cuenta.' },
    { q: '¿Cuál es la herramienta principal de un estafador?', options: ['La urgencia', 'La paciencia', 'Las tasas bajas'], answer: 0, why: 'Te apuran para que no pienses ni consultes.' },
  ],
  'finanzas-para-independientes': [
    { q: '¿Qué recomienda hacer apenas cobras como independiente?', options: ['Gastar según lo que entró', 'Separar el porcentaje para impuestos y seguro social', 'Invertir todo'], answer: 1, why: 'Nadie te retiene impuestos: esa parte no es tuya.' },
    { q: '¿Cuántas cuentas sugiere el artículo para ordenarte?', options: ['Una sola', 'Tres: negocio, impuestos y personal', 'Una por cliente'], answer: 1, why: 'Separar evita mezclar la plata del negocio con la tuya y la de impuestos.' },
    { q: '¿Qué tamaño de fondo de emergencia conviene a un independiente?', options: ['Un mes', '6 meses o más', 'No lo necesita'], answer: 1, why: 'Los ingresos variables piden un colchón más grande.' },
  ],
};
