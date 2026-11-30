import type { QuizQuestion } from '../article.model';

export const QUIZ_PAREJA: Record<string, QuizQuestion[]> = {
  'hablar-de-plata-en-pareja': [
    { q: '¿Cómo conviene empezar la primera conversación de plata en pareja?', options: ['Por los sueños y metas en común', 'Por los gastos del otro', 'Durante una discusión'], answer: 0, why: 'Empezar por lo que quieren lograr juntos baja la tensión.' },
    { q: '¿Qué daña más la confianza?', options: ['Las deudas ocultas', 'Hablar de dinero', 'Tener metas distintas'], answer: 0, why: 'La honestidad sobre deudas e ingresos es la base.' },
    { q: '¿Qué propone el artículo para mantener el orden?', options: ['Una cita de plata por mes', 'Revisar todo cada día', 'No hablarlo nunca'], answer: 0, why: 'Media hora al mes, corta y sin culpas.' },
  ],
  'cuentas-juntas-separadas-o-mixtas': [
    { q: 'Si uno gana $2,000 y el otro $1,000, ¿cómo se reparten de forma proporcional $1,500 de gastos comunes?', options: ['$750 y $750', '$1,000 y $500', '$1,200 y $300'], answer: 1, why: 'Aportan el 67 % y el 33 % según su ingreso.' },
    { q: '¿Cuál es el modelo más común?', options: ['El mixto: cuenta común para el hogar y una parte personal para cada uno', 'Todo separado', 'Todo junto'], answer: 0, why: 'Combina el «nosotros» con autonomía personal.' },
    { q: '¿Cuándo conviene revisar el acuerdo?', options: ['Cuando algo cambia: empleo, hijo, mudanza', 'Nunca', 'Solo si hay una pelea'], answer: 0, why: 'Lo que era justo antes puede dejar de serlo.' },
  ],
  'gastos-compartidos-del-hogar': [
    { q: '¿Cada cuánto conviene hacer las cuentas de gastos compartidos?', options: ['Una vez al mes', 'Una vez al año', 'Después de cada compra'], answer: 0, why: 'Mensual es suficiente y evita deudas acumuladas.' },
    { q: 'Si ayudas a tus padres económicamente, ¿cómo conviene tratarlo?', options: ['Como un gasto fijo del presupuesto', 'Como algo que sale de lo que sobra', 'No anotarlo'], answer: 0, why: 'Así puedes sostenerlo y planificar el resto.' },
    { q: '¿Qué evita el clásico «yo pensé que habíamos dicho otra cosa»?', options: ['Ponerlo por escrito', 'Pagar todo uno solo', 'No compartir gastos'], answer: 0, why: 'Aunque sea en un mensaje, deja claro lo acordado.' },
  ],
  'hijos-y-dinero': [
    { q: 'Antes de que llegue un hijo, ¿qué conviene hacer con el fondo de emergencia?', options: ['Hacerlo crecer', 'Gastarlo en el cuarto del bebé', 'Cerrarlo'], answer: 0, why: 'Los primeros meses tienen muchos imprevistos.' },
    { q: '¿Qué enseñan los tres frascos de la mesada?', options: ['Gastar, ahorrar y compartir', 'Comprar, vender y prestar', 'Pagar deudas'], answer: 0, why: 'Dividir la mesada enseña a decidir.' },
    { q: '¿Cómo aprenden más los chicos sobre dinero?', options: ['Con el ejemplo de lo que ven en casa', 'Solo con clases', 'A los 18 años'], answer: 0, why: 'Hablar de plata con naturalidad ya es educación financiera.' },
  ],
  'comprar-casa-hipoteca': [
    { q: '¿Qué porcentaje del ingreso neto no debería superar la cuota de la hipoteca, como regla prudente?', options: ['30 %', '50 %', '70 %'], answer: 0, why: 'Y el total de deudas, no más del 40 %.' },
    { q: 'Además del abono, ¿qué hay que presupuestar?', options: ['Gastos de cierre: avalúo, notaría, registro y seguros', 'Nada más', 'Solo la mudanza'], answer: 0, why: 'Pueden ser varios miles de dólares.' },
    { q: '¿Conviene vaciar el fondo de emergencia para el abono?', options: ['Sí', 'No: la casa trae gastos inesperados desde el primer mes', 'Solo si el banco lo pide'], answer: 1, why: 'Necesitarás ese colchón para imprevistos.' },
  ],
  'proteger-a-tu-familia': [
    { q: '¿Cuándo es importante un seguro de vida?', options: ['Cuando otras personas dependen de tu ingreso', 'Siempre que tengas tarjeta', 'Solo después de los 60'], answer: 0, why: 'Reemplaza tu ingreso si faltas.' },
    { q: '¿Por qué revisar los beneficiarios de tus seguros y cuentas?', options: ['Un formulario desactualizado puede dejar el dinero a quien no querías', 'Porque vencen cada mes', 'Para bajar la prima'], answer: 0, why: 'Revísalos tras casarte, separarte o tener hijos.' },
    { q: '¿Qué suele ser más barato?', options: ['Un seguro de vida a término', 'Un seguro de vida con ahorro', 'Son iguales'], answer: 0, why: 'Los que combinan ahorro suelen costar mucho más.' },
  ],
  'casarse-sin-endeudarse': [
    { q: '¿Qué es lo que más mueve el costo de una boda?', options: ['La lista de invitados', 'El color de las flores', 'La fecha de las invitaciones'], answer: 0, why: 'Cada invitado suma comida, bebida y espacio.' },
    { q: '¿Qué hacer si las familias van a ayudar?', options: ['Acordar montos concretos desde el principio', 'Esperar a ver cuánto dan', 'No decirles el presupuesto'], answer: 0, why: 'Evita sorpresas y deudas al final.' },
    { q: 'Después de la boda, ¿qué conviene revisar?', options: ['Beneficiarios en seguros y cuentas', 'Nada', 'Solo las fotos'], answer: 0, why: 'Es un buen momento para ordenar la vida financiera en común.' },
  ],
  'mesada-y-primeras-lecciones': [
    { q: '¿Qué enseña una mesada fija en un día fijo?', options: ['A planificar', 'A pedir más', 'A gastar rápido'], answer: 0, why: 'La regularidad permite organizarse.' },
    { q: 'Si el niño gasta toda la mesada el primer día, ¿qué conviene?', options: ['Que espere a la próxima', 'Darle más de inmediato', 'Quitarle la mesada para siempre'], answer: 0, why: 'Un error pequeño ahora evita uno grande después.' },
    { q: 'Con adolescentes, ¿qué recomienda el artículo?', options: ['Explicar cómo funciona una tarjeta antes de que tenga una', 'Darles una tarjeta de crédito sin explicar', 'Eliminar la mesada'], answer: 0, why: 'Aprender antes de usarla evita deudas tempranas.' },
  ],
  'ayudar-a-tus-padres': [
    { q: '¿Cómo conviene tratar la ayuda a tus padres?', options: ['Como un monto fijo dentro del presupuesto', 'Como lo que sobre cada mes', 'Con préstamos'], answer: 0, why: 'Así puedes sostenerla en el tiempo.' },
    { q: 'Si son varios hermanos, ¿qué recomienda el artículo?', options: ['Acordar cuánto aporta cada uno', 'Que pague el mayor', 'Que pague quien vive más cerca'], answer: 0, why: 'Repartir evita resentimientos.' },
    { q: '¿Qué significa la comparación con la mascarilla de oxígeno?', options: ['Primero asegurar tu propio futuro para poder ayudar', 'Dejar de ayudar', 'Ayudar solo en emergencias'], answer: 0, why: 'Si no ahorras para tu retiro, mañana alguien tendrá que ayudarte a ti.' },
  ],
  'remesas-sin-perder-en-comisiones': [
    { q: '¿Cuál suele ser el costo más grande y menos visible de una remesa?', options: ['El margen del tipo de cambio', 'La comisión fija', 'El comprobante'], answer: 0, why: 'La diferencia con el tipo de cambio del mercado puede pesar más que la comisión.' },
    { q: 'Para comparar servicios, ¿qué número importa?', options: ['Cuánto recibe al final la otra persona', 'La comisión anunciada', 'La rapidez'], answer: 0, why: 'Incluye comisión y tipo de cambio.' },
    { q: 'Si la comisión es fija, ¿qué suele salir más barato?', options: ['Enviar menos veces montos mayores', 'Muchos envíos pequeños', 'Es igual'], answer: 0, why: 'Pagas la comisión fija menos veces.' },
  ],
  'separacion-y-finanzas': [
    { q: 'Si tienen deudas en común, ¿quién responde ante el banco?', options: ['Ambos, aunque el acuerdo entre ustedes diga otra cosa', 'Solo quien se queda con el bien', 'Nadie'], answer: 0, why: 'El acuerdo privado no cambia el contrato con el banco.' },
    { q: '¿Qué conviene actualizar tras una separación?', options: ['Beneficiarios y, si corresponde, el testamento', 'Nada', 'Solo la dirección'], answer: 0, why: 'Evita que el dinero quede para quien ya no corresponde.' },
    { q: 'Antes de firmar acuerdos de división de bienes, ¿qué recomienda el artículo?', options: ['Consultar con un abogado', 'Firmar rápido para terminar', 'Decidirlo por mensaje'], answer: 0, why: 'Una decisión apurada puede costar durante años.' },
  ],
};
