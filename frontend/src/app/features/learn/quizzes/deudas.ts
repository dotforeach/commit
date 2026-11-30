import type { QuizQuestion } from '../article.model';

export const QUIZ_DEUDAS: Record<string, QuizQuestion[]> = {
  'tarjeta-minimo-vs-total': [
    { q: '¿Qué pasa si pagas solo el mínimo de la tarjeta?', options: ['No pagas intereses', 'Pagas intereses sobre todo lo que no cancelaste', 'Mejora tu historial más rápido'], answer: 1, why: 'El mínimo cubre sobre todo intereses; la deuda baja muy lentamente.' },
    { q: '¿Qué porcentaje de tu límite conviene no superar?', options: ['30 %', '70 %', '100 %'], answer: 0, why: 'Un uso alto del límite puede afectar tu historial en la APC.' },
    { q: '¿Por qué evitar el adelanto de efectivo?', options: ['Porque no se puede pagar', 'Suele tener cargos y una tasa mayor desde el primer día', 'Porque no suma puntos'], answer: 1, why: 'Es una de las formas más caras de usar la tarjeta.' },
  ],
  'apc-historial-crediticio': [
    { q: '¿Qué es la APC?', options: ['Un banco del Estado', 'La entidad que reúne tu historial de pagos de deudas', 'Una aseguradora'], answer: 1, why: 'Bancos y financieras la consultan antes de prestarte.' },
    { q: '¿Qué es lo que más suma a tu historial?', options: ['Pagar siempre a tiempo', 'Pedir muchos créditos', 'No tener ninguna deuda nunca'], answer: 0, why: 'La puntualidad es lo más importante.' },
    { q: 'Alguien te ofrece «limpiar tu APC» a cambio de dinero. ¿Qué haces?', options: ['Aceptar', 'Desconfiar: el historial se mejora pagando a tiempo', 'Pagar la mitad'], answer: 1, why: 'No hay atajos; además tienes derecho a pedir que corrijan errores sin pagar.' },
  ],
  'bola-de-nieve-vs-avalancha': [
    { q: 'En el método avalancha, ¿a qué deuda va el dinero extra?', options: ['A la de menor saldo', 'A la de tasa más alta', 'A la más antigua'], answer: 1, why: 'Es el método que menos intereses te cuesta.' },
    { q: '¿Cuál es la ventaja de la bola de nieve?', options: ['Paga menos intereses', 'Cancelas deudas enteras rápido y eso motiva', 'Baja la tasa de las deudas'], answer: 1, why: 'Ver deudas canceladas ayuda a no abandonar el plan.' },
    { q: 'Con cualquier método, ¿qué hay que hacer siempre?', options: ['Pagar todos los mínimos', 'Dejar de pagar la deuda más chica', 'Pedir un préstamo nuevo'], answer: 0, why: 'Así evitas atrasos y recargos mientras atacas una deuda.' },
  ],
  'tasa-nominal-efectiva-costo-total': [
    { q: 'Una tasa nominal del 18 % pagada mensualmente equivale a una efectiva de…', options: ['Exactamente 18 %', 'Cerca de 19.6 %', 'Menos de 18 %'], answer: 1, why: 'La capitalización mensual hace que la efectiva sea mayor que la nominal.' },
    { q: '¿Qué cifra hay que comparar entre dos préstamos?', options: ['Solo la cuota', 'El costo total: cuotas por cantidad de cuotas más cargos', 'El plazo'], answer: 1, why: 'Una cuota baja puede esconder un costo total alto.' },
    { q: '¿Qué efecto tiene estirar el plazo?', options: ['Baja la cuota y sube el total de intereses', 'Baja la cuota y los intereses', 'No cambia nada'], answer: 0, why: 'Pagas intereses durante más tiempo.' },
  ],
  'prestamos-descuento-directo': [
    { q: '¿Por qué los préstamos por descuento directo suelen tener tasas más bajas?', options: ['Porque la cuota sale del salario y el banco corre menos riesgo', 'Porque son del Estado', 'Porque no tienen plazo'], answer: 0, why: 'El cobro asegurado reduce el riesgo para el banco.' },
    { q: '¿Qué riesgo tiene refinanciar antes de terminar para sacar más dinero?', options: ['Ninguno', 'Que la deuda no se termine nunca', 'Que te bajen el sueldo'], answer: 1, why: 'Es la forma más común de quedar endeudado por años.' },
    { q: 'Si pierdes el empleo, ¿qué pasa con el préstamo?', options: ['Se cancela solo', 'La deuda sigue y tienes que pagarla por tu cuenta', 'Lo paga la CSS'], answer: 1, why: 'Deja de descontarse sola, pero la deuda continúa.' },
  ],
  'consolidar-y-refinanciar': [
    { q: '¿Qué es consolidar deudas?', options: ['Tomar un préstamo nuevo para pagar varias, idealmente a menor tasa', 'Dejar de pagar', 'Pedir aumento de límite'], answer: 0, why: 'Juntas varias deudas en una sola, más barata si se hace bien.' },
    { q: '¿Cuándo NO conviene consolidar?', options: ['Si solo baja la cuota porque estira el plazo', 'Si baja el costo total', 'Si cambiaste tu presupuesto'], answer: 0, why: 'Bajar la cuota a costa de más años suele costar más.' },
    { q: '¿Cuál es el error que hace que todo vuelva?', options: ['Volver a usar las tarjetas que se liberaron', 'Pagar a tiempo', 'Pedir el acuerdo por escrito'], answer: 0, why: 'Terminas con la deuda nueva y las viejas otra vez llenas.' },
  ],
  'deuda-buena-y-deuda-mala': [
    { q: '¿Cuál suele ser una deuda razonable?', options: ['Financiar vacaciones', 'Una hipoteca con una cuota prudente', 'Pagar el súper con la tarjeta porque no alcanza'], answer: 1, why: 'Construye patrimonio y dura más que la deuda.' },
    { q: '¿Qué pregunta ayuda a decidir si endeudarte?', options: ['¿Me la aprueban rápido?', '¿Me ayuda a tener más ingresos o patrimonio, o algo que durará más que la deuda?', '¿La cuota es la más baja?'], answer: 1, why: 'Si lo que compras se termina antes que la deuda, probablemente no conviene.' },
    { q: '¿Qué referencia da el artículo para el total de cuotas?', options: ['No más del 30 % al 40 % del ingreso neto', 'Hasta el 80 % del ingreso', 'No hay límite si es deuda buena'], answer: 0, why: 'Aun la deuda buena se vuelve mala si la cuota te ahoga.' },
  ],
  'prestamos-informales-gota-a-gota': [
    { q: 'Un préstamo de $100 que se paga con $120 en un mes, ¿es barato?', options: ['Sí, solo 20 %', 'No: equivale a una tasa anual altísima', 'Depende del prestamista'], answer: 1, why: 'Un 20 % mensual es muchísimo más caro que cualquier tarjeta.' },
    { q: '¿Qué protección tienes con un prestamista informal?', options: ['La de la Superintendencia de Bancos', 'Prácticamente ninguna', 'La de la APC'], answer: 1, why: 'No hay contrato claro ni supervisión.' },
    { q: '¿Cuál es la mejor protección contra el gota a gota?', options: ['Un fondo de emergencia, aunque sea pequeño', 'Tener dos prestamistas', 'Pagar solo los intereses'], answer: 0, why: 'Así no necesitas recurrir a ellos en una urgencia.' },
  ],
  'cuotas-sin-interes-y-compras-a-plazos': [
    { q: 'Si pagando de contado te dan un descuento, las cuotas «sin interés»…', options: ['Siguen sin costo', 'Sí tienen un costo: pagas más que de contado', 'Son más baratas'], answer: 1, why: 'La diferencia con el precio de contado es el costo real.' },
    { q: '¿Qué son las cuotas, según el artículo?', options: ['Ingresos futuros que ya gastaste', 'Una forma de ahorrar', 'Un beneficio sin riesgo'], answer: 0, why: 'Comprometen tus próximos meses.' },
    { q: 'Cinco compras con cuota de $40, ¿cuánto suman al mes?', options: ['$40', '$100', '$200'], answer: 2, why: 'Cuotas pequeñas acumuladas pesan mucho en el presupuesto.' },
  ],
  'prestamo-de-auto': [
    { q: '¿Qué costo del carro suele olvidarse?', options: ['La depreciación', 'La cuota', 'El color'], answer: 0, why: 'El carro pierde valor cada año, aunque no lo pagues en efectivo.' },
    { q: '¿Qué plazo máximo sugiere la regla de referencia?', options: ['4 años', '7 años', '10 años'], answer: 0, why: 'Plazos largos hacen que debas más de lo que vale el carro.' },
    { q: '¿Por qué un carro usado de pocos años suele convenir?', options: ['Porque otro ya pagó la mayor depreciación', 'Porque no necesita seguro', 'Porque no se puede financiar'], answer: 0, why: 'La mayor pérdida de valor ocurre en los primeros años.' },
  ],
  'atrasos-negociar-y-reclamar': [
    { q: '¿Cuándo conviene hablar con tu acreedor?', options: ['Antes de atrasarte', 'Cuando te llamen de cobros', 'Nunca'], answer: 0, why: 'Cuanto antes, más opciones tienes.' },
    { q: 'Si un banco te trata mal al cobrar, ¿dónde puedes reclamar?', options: ['En la Superintendencia de Bancos', 'En la APC', 'En la CSS'], answer: 0, why: 'La Superintendencia de Bancos atiende reclamos contra bancos.' },
    { q: '¿Cómo deben quedar los acuerdos de pago?', options: ['De palabra', 'Por escrito, guardando los comprobantes', 'Solo en un mensaje de voz'], answer: 1, why: 'Te protege si después hay diferencias.' },
  ],
};
