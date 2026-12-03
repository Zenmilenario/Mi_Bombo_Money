# Doblón (Flutter)

## Cifrado de invitados — preparado el 11/11/2026

El lote iOS 0.7.16 (57) / Flutter 0.13.0 (9) incorpora cifrado de aplicación para las finanzas y el aprendizaje cloud de invitados, con código de recuperación guardado por la persona y excepción de desarrollo administrada en el servidor. La IA sigue entrenando y prediciendo en el dispositivo. No se comparten sus correcciones en un modelo colectivo. El Worker bancario sigue procesando los datos de conexión; este cifrado protege la copia activa en Supabase, no elimina el acceso técnico al tramo bancario.

**Estado: local, no desplegado.** Requiere CI macOS, migración coordinada `20261111000300_client_encryption.sql`, registro privado de la identidad de desarrollo y prueba física. No instalar estos clientes contra un servidor sin la nueva política. Véase [Privacidad, recuperación y límites](../CloudBackend/privacy-encryption.md).

Desde el 10 de noviembre de 2026 esta es la app única de Doblón para Android y, más adelante, para iPhone (ver la nota «Paridad iPhone y Android»).

Primera versión para Android, en Flutter. Entra con la misma cuenta de Doblón que en el iPhone y muestra las mismas finanzas desde la nube (Supabase, función `finance_snapshot`).

## Fiabilidad y paridad (0.12.0, compilación 8)

Lote preparado el 11 de noviembre de 2026 en `claude/flutter-lote-1`. Corrige Flutter, actualmente usado en Android. No modifica el cliente Swift instalado en iOS, el Worker ni el esquema SQL.

- **Aislamiento bancario:** cada cuenta se descarga e incorpora por separado. El fallo de una descarga o de su guardado no descarta las demás. Las esperas y los errores se muestran por banco. Las consultas tienen tiempo máximo de respuesta.
- **Actualización automática:** al abrir, volver a primer plano y cada 30 segundos mientras está abierta se comprueba qué trabajo corresponde. Eso no implica una consulta al banco cada 30 segundos: las descargas correctas esperan seis horas; los fallos, diez minutos; se respetan `Retry-After` y un mínimo de un minuto entre intentos, incluso manuales. Los plazos se guardan por perfil y sobreviven al cierre.
- **Selección de cuentas:** solo se descargan las asociadas explícitamente. Mis bancos permite elegir una cuenta existente o crear otra. Las secundarias quedan fuera hasta seleccionarlas. Una cuenta archivada no se recrea ni se duplica; se recupera desde Cuentas.
- **Revisión recuperable:** la descarga pendiente de incorporar se guarda en el almacenamiento privado del perfil. Si falla la nube se reintenta sin pedirla otra vez al banco. Las coincidencias guardadas siguen disponibles tras reabrir. Una revisión pendiente ya guardada no reescribe la nube en cada comprobación. Se conserva hasta resolverla o cerrar sesión; está fuera de las copias financieras y del aprendizaje.
- **Reservas entre cuentas:** el formulario admite trasladar una reserva junto con una transferencia. Su pago posterior consume la reserva de destino y queda fuera del presupuesto. Se valida toda la secuencia para impedir que editar un traslado deje sin respaldo un pago posterior.
- **Aportaciones fraccionadas:** Movimientos ofrece «Revisar aportaciones» cuando varios cargos pueden cubrir un plan periódico de inversión. No fija importes ni nombres de personas: usa cuentas, frecuencia, período y suma pendiente. La persona confirma; una combinación de importes por sí sola no demuestra que sean inversiones. La operación sustituye los apuntes previstos por los cargos reales de forma conjunta, conserva sus claves bancarias y vuelve a validar la copia cloud antes de guardar. Los casos ambiguos requieren selección; un abono de destino coincidente exige revisar primero el traspaso. La IA no transforma por su cuenta los candidatos de esa conciliación.
- **Recuperación cloud:** reintenta los cambios guardados sin internet y recupera cambios de otro dispositivo en primer plano. Las escrituras locales y financieras se coordinan para evitar archivos temporales concurrentes y sobrescrituras de una copia antigua. Se comprueba el perfil antes de incorporar resultados asíncronos.

Regresiones: `test/bank_sync_test.dart`, `test/banking_safety_test.dart`, `test/contributions_test.dart`, `test/cloud_retry_test.dart` y `test/screens_test.dart`. Los casos ficticios de combinaciones están en `Tests/Fixtures/contribution_recognition_cases.json`. Todos se ejecutan en el workflow Android mediante `flutter test`. Queda validar el commit en GitHub y los recorridos físicos en Android; compilar Flutter para iOS y reemplazar Swift sigue pendiente.

Validación local del lote: 76 pruebas Flutter correctas, `flutter analyze` sin incidencias, tres controles de activación CI correctos y APK Release 0.12.0 (8) compilado. No equivale a comprobar conexiones bancarias reales ni la instalación en un dispositivo.

## Qué hace

- **Entrada:** con la misma cuenta de Doblón; alta de cuenta nueva y bloqueo con Face ID, huella o PIN del móvil, o con el correo y la contraseña de la cuenta; el bloqueo cubre todas las pantallas y, al salir de la app, una cubierta oculta los datos también en la vista de apps recientes.
- **Inicio** (0.25.0):
  - Disponible en su tarjeta, con lo reservado, retenido e invertido;
  - el mes: gastos, ingresos y ahorro, lo presupuestado con su ritmo y margen, y el calendario de gasto diario (cada día lista sus movimientos);
  - patrimonio con su variación del mes y la línea desde el primer mes con historial (valor y fecha al tocarla);
  - presupuestos y objetivo destacado.
- **Abajo:** Don Bigotes (avatar con contador de avisos) y «+ Añadir» (una pulsación), flotantes y separados sobre las pestañas; las etiquetas de las pestañas se ocultan, sin partirse, cuando no caben al tamaño de texto elegido; la cabecera se recoge al bajar.
- **Plataformas:** el mismo código en iOS y Android; solo «Pagos con Apple Pay» es exclusivo de iOS.
- **Movimientos:**
  - apuntar, editar y borrar; categorizar uno o varios. Al guardar (0.34.1), el formulario no admite toques mientras guarda («Guardando…»), guarda una sola vez y cierra solo su pantalla: lo que siga abierto encima, como el menú de categorías, se cierra antes como cancelado (`closeOwnScreen` en `lib/screens/navigation.dart`, usado por todas las pantallas que se cierran tras guardar o borrar). Si el guardado falla en el dispositivo, la edición se conserva para reintentar; si falla la nube, queda en la cola y se sube después;
  - alta con el importe enfocado, la cuenta sin adivinar y lo opcional en «Más opciones»;
  - «Pendiente»: posibles duplicados o categoría incompatible (la categoría es opcional y no cuenta como tarea);
  - herramientas de revisión y entrenamiento de la IA solo para el administrador, en Ajustes › Avanzado;
  - filtros y detalle;
  - «Revisar y unir»: traspasos entre tus cuentas (también si un lado ya era traspaso) y duplicados, comparados, con vista previa del efecto en los saldos y deshacer; con la cuenta de administrador, «Unir o conciliar» dos movimientos elegidos a mano;
  - categoría sugerida por tus reglas, con opción de recordar la regla;
  - pagos con dinero reservado.
- **Cuentas:**
  - crear, editar, archivar y recuperar cuentas;
  - actualizar o regularizar el saldo a mano, con concepto y diferencia calculada, y deshacerlo desde «Ajustes de saldo»;
  - tarjetas, dinero reservado y últimos movimientos de cada cuenta.
- **Inversiones con comisión** (0.35.0, `lib/investments.dart`):
  - una orden comprada desde el efectivo de un bróker es un traspaso del efectivo a la cuenta de tipo Inversión por el capital, y su comisión un movimiento «comisión» del mismo efectivo, vinculado a la orden (`externalID` `investment-fee:<id de la orden>` e identificador derivado de la orden, sin campos nuevos ni migración); la salida del efectivo es la suma y la cartera solo recibe el capital;
  - qué es una aportación lo decide el tipo de la cuenta de destino (Inversión), no el nombre de la categoría; si la categoría parece de inversión y el destino no es una cartera, el formulario lo advierte;
  - en el formulario de un traspaso a una cartera, el importe es el total cargado y la comisión, opcional, se escribe aparte; se muestra y valida el desglose (lo invertido, la comisión y la salida total); orden y comisión se guardan, corrigen y borran juntas;
  - la comisión no cuenta como gasto del día a día ni en presupuestos; Inicio (resumen del mes) y Cuentas (Inversiones) muestran aportado, retirado y comisiones del mes por separado, y el valor registrado de las carteras; aportar no es rentabilidad;
  - el banco (Enable Banking) no envía comisiones ni desglose: llegan el importe total y el concepto. Un cargo posterior se propone para conciliar con la orden registrada a mano (el total de orden y comisión, o cada parte si llegan separadas), sin insertar otra salida;
  - una valoración posterior de la cartera sustituye al saldo anterior y no suma otra vez la aportación; la inclusión en el patrimonio se respeta;
  - «Invertido» (Inicio y Cuentas, 0.35.2) es el resumen de inversión: por defecto todas las carteras activas, también las que están fuera del patrimonio; desde «Ver carteras» (`lib/screens/invested_breakdown.dart`) se elige cuáles lo forman. Es una decisión distinta de la inclusión en el patrimonio, que se mantiene en cada cuenta y no cambia. Desde la 0.36.0 la elección se guarda con cada cuenta en la nube (`inInvestmentSummary`, columna `in_investment_summary`, migración `20261124000100_investment_summary.sql`; vacío significa «sí»), así que es la misma en todos los dispositivos de la persona; la que la 0.35.2 guardaba en el dispositivo se traslada una vez a la nube. La usan igual Inicio, Cuentas y la línea de inversión del mes. El desglose muestra cada cartera con su valor, si cuenta en el patrimonio y de dónde sale: la valoración que indicaste o el saldo comunicado por el banco, con su fecha (y su antigüedad si pasa de una semana), más los movimientos posteriores; no es una cotización en tiempo real.
- **Disponible** (0.35.1): el mismo en Inicio y Cuentas, el dinero disponible de las cuentas corrientes, de ahorro, efectivo y otras del patrimonio, menos lo que el banco retiene en esas mismas cuentas (`spendableHolds`), una sola vez: el saldo del banco que se usa es el contable, que no incluye las retenciones. Las retenciones de tarjetas de crédito o de cuentas fuera del patrimonio no lo reducen.
- **Reservas:** dinero apartado en una cuenta (un pago futuro o un colchón): sale del disponible libre; los pagos que cubre y los ingresos destinados a ella quedan fuera del resultado cotidiano (Inicio, Movimientos, calendario, análisis y presupuestos), que muestran aparte el historial completo; los traslados solo cambian dónde está.
- **«Pídeme algo» con Don Bigotes** (0.38.0, fase 1, `lib/assistant.dart`, `lib/screens/assistant_screen.dart`): en la hoja de Don Bigotes, una conversación para apuntar o consultar con una frase. Lo entiende el propio dispositivo con reglas en español: nada sale de él, funciona sin conexión y no cuesta nada.
  - Gastos e ingresos («He gastado 24 € cenando con la de Bankinter»), reservas («Reserva 200 € para vacaciones»), movimientos («Muéstrame las compras de este mes») y resúmenes («¿Cuánto he gastado este mes?»). Importes y fechas como se escriben en España («4.378», «24,50», «ayer», «el lunes», «el 3 de noviembre»; nunca en el futuro).
  - Interpretar y ejecutar van separados: la frase se convierte en una intención cerrada; la app la resuelve con tus cuentas y categorías y con las reglas del formulario (`TransactionDraft.validate`, `saveOperation`). Solo pregunta lo que falta; nunca elige sola entre dos cuentas parecidas. La categoría la propone tu historial y es opcional.
  - Antes de guardar, una tarjeta con los datos y su efecto (saldo, disponible, presupuesto, aviso de posible duplicado) y los botones Confirmar, Corregir (abre el formulario de siempre ya relleno) y Cancelar. Confirmar aplica la operación una sola vez con su propio identificador; después se puede ver el movimiento o deshacerlo.
  - Las consultas se responden en el dispositivo y no guardan nada. Los pagos a plazos, la simulación «¿y si gasto…?» y los traspasos abren su pantalla (fase 3). Apuntar un traspaso nunca mueve dinero en el banco.
  - **0.39.0 (corrección tras probarlo en el iPhone):** el intérprete distingue consultar de registrar con señales combinadas (pregunta o petición de ver, tiempo verbal, importe, periodo) y no por una palabra suelta: «¿Y qué he comprado este mes?» enseña los gastos del mes y no abre un alta. La conversación recuerda la última consulta y el borrador: «No, qué cosas» o «¿y el mes pasado?» conservan el periodo; «No, eran 45 €», «fue ayer», «categoría Ocio» o «mejor con la de Naranja» corrigen el borrador sin reiniciarlo (la tarjeta anterior ya no se puede confirmar); si cambias de tema, el borrador queda apartado de forma explícita y se recupera con «retómalo». Si «compras» puede ser la categoría o todos los gastos, lo pregunta una vez. Tolera faltas («conpras», «reserba», «gasolna», «q he gastado»).
  - **Pagos a plazos en el chat:** «4.378 € en 12 meses» prepara un plan (nunca un gasto de hoy): pregunta solo lo que falta (tipo, nombre, primer vencimiento, cuenta y si la compra o el préstamo ya están apuntados) y enseña el calendario antes de guardarlo con `savePlanOperation`. «300 € al mes durante 12 meses» es la cuota, no el total. «He pagado la cuota del sofá» registra el pago de la siguiente cuota del plan (`paymentOperation`); «¿Cuánto me queda del sofá?» consulta lo pendiente. Las simulaciones y los traspasos todavía no se preparan en el chat: lo dice y ofrece su pantalla.
  - **Concepto y categoría:** el concepto sale de la frase («en la gasolinera» → «Gasolinera») y se conserva mientras se completan los datos. La categoría se propone con las reglas de la persona, su aprendizaje personal y pistas sobre sus propias categorías; si no está clara (una gasolinera vende más que combustible), pregunta. Solo una operación confirmada enseña al aprendizaje, igual que el formulario.
  - **Cifras y teclado:** el disponible de la vista previa descuenta las retenciones del banco como en Inicio y Cuentas. Tocar una zona vacía de la conversación o desplazarla oculta el teclado sin perder lo escrito; el campo y la última tarjeta quedan visibles; las líneas se adaptan al texto ampliado.
  - **Fase 2, frases libres (0.40.0):** en Ajustes › A tu gusto, «Frases libres con Don Bigotes» (apagado por defecto y para cada persona, con su aviso de qué se envía). Activado, cada frase nueva se interpreta en el servidor con Cloudflare Workers AI (`@cf/meta/llama-3.3-70b-instruct-fp8-fast`, plan gratuito) a través del Worker (`BankingBackend/src/assistant.mjs`, ruta `POST /v1/assistant/interpret`), que exige la sesión de Supabase de la persona, limita a 40 frases al día por persona y 110 para todo el servidor (por debajo de las 10.000 neuronas gratuitas) y valida la respuesta contra un esquema cerrado. Se envían la frase, la fecha de hoy, los nombres de cuentas, tarjetas, categorías y pagos a plazos, la última consulta y el borrador en palabras; nunca saldos, movimientos, IBAN ni conceptos del banco. Nada se guarda ni se registra en el servidor. La app vuelve a validar la intención y la resuelve con las mismas reglas, preguntas, vista previa y confirmación que antes; las respuestas a una pregunta (cuenta, categoría…) se entienden en el móvil sin gastar frases. Si el modelo falla, no hay conexión o se agota el cupo, sigue con las reglas y lo dice.
  - **Borrador coherente (0.41.0):** con un borrador abierto, cada frase lo actualiza salvo que abra claramente otro tema (una pregunta o consulta, u otra operación con su propio importe). El importe solo cambia si la frase habla de dinero (€, euros, importe, total) o si es lo que se preguntó; en un plan, un número dentro de una fecha es el día, nunca el importe ni las cuotas. Si dicen el día sin el mes («el 5 de cada mes»), pregunta solo el mes con fechas concretas; «a primeros», «a mediados» o «el día que quieras» se proponen como una fecha concreta para confirmar. Lo que no entiende no reinicia ni aparta el borrador: vuelve a preguntar el dato que falta. Lo apartado por un cambio de tema real vuelve con «Seguir con lo apartado». El intérprete externo recibe el borrador en palabras con la pregunta pendiente e instrucciones para responder con una corrección; su respuesta pasa por las mismas guardas.
  - **Límite de las reglas y mejora preparada:** las reglas entienden las formulaciones previstas y sus variaciones, no cualquier frase. La intención que produce el intérprete es un esquema cerrado (`assistantIntentSchema`, validado por `AssistantIntent.fromJson`); la fase 2 (Cloudflare Workers AI gratuito, decidida el 25/11) solo tendría que rellenarlo. No está activada ni desplegada.
- **La previsión cuenta la nómina de fin de mes** (0.58.0):
  - **El fallo:** la previsión solo contaba gastos. Lo que se repite en el historial (una nómina, un recibo sin cargo periódico) exige que llegue más o menos el mismo día de cada mes, y ese día se medía en línea recta, del 1 al 31. Una nómina que entra el último día laborable, algunos meses el 1 o el 2 del siguiente, parecía que cambiaba de día 29 días: se tomaba como un ingreso irregular y nunca se contaba.
  - **La solución:** los días del mes se miden en círculo, así que el 30 y el 1 están a dos días.
    - El día habitual es el más cercano a todos; lejos del cambio de mes da el mismo resultado que antes.
    - Cerca del cambio de mes, un ingreso cuenta como llegado por cercanía y no por mes del calendario: la nómina pagada el 1/12 es la de noviembre y diciembre sigue esperándose.
    - Lo que de verdad no tiene un día fijo sigue sin suponerse.
- **Una sola forma de clasificar** (0.57.0):
  - **Se aplica solo, al llegar del banco:** solo la evidencia de la propia persona, en este orden:
    1. su regla;
    2. su historial (el mismo concepto, dos veces, siempre igual);
    3. su último pago igual (pagos que se repiten).

    Muestra de dónde viene y se puede quitar. No cambia respecto a versiones anteriores.
  - **Se propone para confirmar, igual en todas partes** (formulario, detalle del movimiento, «Aplicar las propuestas», importación CSV y chat):
    1. el modelo entrenado con tus movimientos;
    2. una marca conocida;
    3. lo que significa el concepto.

    Antes, el significado solo lo usaba el chat. Cada propuesta dice de dónde viene: «Usar propuesta de IA» o «Usar propuesta por el concepto».
  - **Lo que no se propone:** un Bizum o una transferencia no se toman como una compra por su significado, igual que con las marcas. Lo que no dice qué es no recibe propuesta.
  - **Métricas de acierto:** cuentan también el significado del concepto, sin cambiar el formato compartido mientras no se use.
  - **Pruebas:** `test/classifier_baseline_test.dart` fija lo que devuelve cada camino con los mismos datos. Lo que ya se aplicaba o proponía no cambia; solo se añaden las propuestas por el significado donde antes no había ninguna.
- **Ajustar el saldo de una cuenta conectada que no envía saldo** (0.56.0): el detalle de una cuenta conectada cuyo banco no manda el saldo (como Trade Republic, con la etiqueta «Sin saldo del banco») ofrece «Actualizar saldo» con el que se ve en la app del banco. Queda como un ajuste que se puede deshacer. Si el banco sí envía el saldo, no se ofrece, porque manda el del banco.
- **Menos texto para los invitados, las mismas acciones** (0.55.0): el administrador sigue viéndolo todo. Para un invitado:
  - **Detalle de un movimiento:** la tarjeta «Identificar operación» solo aparece en las cuentas que tienen su cuenta de inversión (Saveback, Round up…). Se titula «¿Qué es este movimiento?» y no lleva los textos ni los interruptores de entrenamiento.
  - **Tarjetas del chat:** muestran la línea principal y el resto bajo «Ver detalle».
  - **Textos más cortos:** en Pagos que se repiten, en el detalle de un cargo previsto y en los avisos de Don Bigotes sobre reservas.
  - **Arreglo para todos:** el botón «Identificar operación» ya no se corta en pantallas estrechas.
- **El Saveback, como ingreso en la cuenta de inversión** (0.54.0):
  - **Por qué:** el banco paga el Saveback directamente en tu plan y nunca pasa por tu efectivo. La conexión con el banco lo envía en la cuenta de efectivo, unas veces como abono y otras como cargo hacia las inversiones, así que el saldo de efectivo dejaba de cuadrar con el del banco.
  - **Qué hace ahora:** cuando dices que un movimiento es el Saveback (en «Identificar operación» o en el chat), pasa a ser un ingreso en la cuenta de inversión del mismo banco, con tu categoría de recompensas. Si el banco no tiene cuenta de inversión, usa la única a la que van sus traspasos de inversión.
    - Cuenta una sola vez, como recompensa, sin tocar el efectivo.
    - Conserva su referencia del banco.
    - Se puede deshacer.
  - **En el chat:** «corrígeme el Saveback del 1 de noviembre a la cuenta de valores» ya no intenta cambiar la cuenta de origen de un traspaso. Busca el movimiento por fecha o importe y, si hay varios, pregunta cuál.
  - **Sin suposiciones:** nada se aplica solo por el importe o la fecha. Hace falta que lo identifiques; la tarjeta de identificación lo propone cuando ha aprendido de tus identificaciones anteriores.
- **Un abono convertido en traspaso sigue entrando en su cuenta** (0.53.0): en el formulario, al cambiar un ingreso a «Traspaso», su cuenta pasa a ser el destino (donde entró el dinero) y se pide de qué cuenta salió. Al volver a ingreso o gasto, la cuenta queda donde estaba. Antes se quedaba como origen: el dinero que el banco dice que entró contaba como si saliera, y el saldo se desviaba el doble del importe.
- **Pagos que se repiten con su categoría y su reserva** (0.52.0):
  - **Mismo compromiso aunque cambie la referencia:** un recibo nuevo del mismo comercio (las palabras que lo nombran, sin referencias, fechas ni importes), en la misma cuenta, del mismo tipo y con un importe parecido (hasta un 10 % o 1 € de diferencia) recibe lo que decidiste la última vez:
    - **la categoría:** salvo que una regla tuya o tu historial den otra;
    - **la reserva:** solo si tiene el dinero en la cuenta que paga ese día, porque lo movió allí un traspaso real ligado a la reserva.

    La categoría y el origen del dinero son decisiones separadas.
  - **Cuando algo no cuadra, se pregunta:**
    - con un importe muy distinto, no se aplica nada;
    - si la reserva no tiene el dinero en esa cuenta, se aplica solo la categoría y Don Bigotes avisa de lo que falta, sin inventar traspasos ni saldo reservado;
    - si un pago queda cubierto solo en parte cuando el anterior lo estaba entero, también avisa.
  - **No es un modelo:** la evidencia son tus propios movimientos ya decididos, que se sincronizan, sobreviven a un reinicio y llegan a todos los dispositivos. Gana la última decisión, así que una corrección se respeta. Ni los borradores ni lo cancelado cuentan.
  - **Ajustes › Pagos que se repiten:** muestra los compromisos, lo que aplican y en cuántos pagos se basan. Cada uno se puede desactivar en todos tus dispositivos (en el aprendizaje compartido solo se guarda una huella, no el concepto). Para cambiar lo que aplica, se cambia su último pago.
  - **Deshacer:** lo aplicado se puede quitar desde el detalle del movimiento, categoría y reserva juntas, y no se vuelve a aplicar.
  - **En el chat, «el adeudo de … hay que sacarlo del dinero reservado»** paga con la reserva el cargo que ya existe, nunca un gasto nuevo:
    - lo encuentra por su comercio, importe y fecha, mirando primero los movimientos mostrados;
    - si hay varios, pregunta cuál, y responder «el de … de 977,50» sigue el mismo flujo;
    - la tarjeta muestra el cargo, la reserva, lo que cubre, lo que queda sin cubrir y su efecto (el saldo del banco no cambia, la reserva en esa cuenta baja y deja de contar como gasto del día a día y de su presupuesto);
    - solo cubre lo que la reserva tiene en la cuenta que pagó; si no tiene nada, dice dónde está su dinero;
    - se puede deshacer.
  - **Saveback, intereses y Round up:** el banco solo manda «Movimiento bancario», así que nada se asigna por importe, signo o fecha.
    - «El de 12,15 es el saveback» propone tu categoría de recompensas, y «el de 24,38 son intereses», la de intereses.
    - «Es el round up» nunca lo convierte en un ingreso nuevo: si su otra parte está en otra cuenta tuya, prepara la transferencia entre ellas; si no, lo dice y no cambia nada.
  - **Un error corregido:** una palabra como «academia» ya no se toma por el verbo «añade».
  - **Movimientos con el texto muy grande:** el importe y la categoría pasan debajo del concepto en vez de cortarse a la derecha.
- **Transferencias entre tus cuentas y categorías por lo que dice el concepto** (0.51.0):
  - **Detección de las dos partes:** un cargo en una cuenta tuya conectada y el mismo importe abonado en otra, como mucho con 3 días de diferencia, forman una pareja candidata.
    - Antes se descartaba cualquier apunte con una categoría que no fuera de traspaso (por ejemplo, «Otros gastos») y cualquier importe con dos opciones. Ahora todas las parejas posibles se proponen en «Revisar y unir» y en el aviso de Don Bigotes.
  - **Unión automática solo en casos inequívocos:** se unen solas, tras cada descarga, las parejas que cumplen todo esto:
    - son la única pareja de ese importe;
    - hay como mucho 2 días de diferencia;
    - el texto del banco dice que es una transferencia o nombra la otra cuenta o su banco («Bizum» nunca cuenta);
    - ninguno de los dos apuntes tiene categoría ni reserva.

    El resto se propone para revisarlo. Las parejas que marcaste para mantener separadas no se unen ni se vuelven a proponer.
  - **La unión:** el cargo pasa a ser una transferencia con origen y destino, con las dos referencias bancarias, el concepto del otro apunte en las notas y su reserva si la tenía.
    - Cada cuenta conserva su −/+ y el patrimonio no cambia.
    - Deja de sumar en ingresos y gastos.
    - Una nueva descarga, un reinicio o una sincronización no vuelven a crear los dos apuntes.
    - Se puede deshacer.
  - **En el chat:** «estos dos son transferencias entre mis cuentas» o «el de 28 de noviembre de 150 es una transferencia» se tratan como conciliar movimientos guardados, no como una consulta de la categoría «Transferencias» ni como una transferencia nueva.
    - Conserva el importe y la fecha que dices y busca primero entre los movimientos mostrados.
    - Si hay varias parejas, pregunta solo cuál.
    - La tarjeta muestra origen, destino, los dos apuntes y el efecto: saldos sin cambio, e ingresos y gastos del mes antes y después. Se confirma y se puede deshacer como cualquier otra tarjeta.
  - **Categorías por lo que dice el concepto:** al pedir categorías para movimientos sin categoría, si no hay regla, historial, modelo ni marca, se propone la categoría que corresponde a lo que dice el concepto («Alimentación…», «Frutería…» → Supermercado; «Veterinario» → Mascotas).
    - Solo si encaja con una de tus categorías y siempre como propuesta que confirmas.
    - Lo que no se reconoce se pregunta.
    - Una categoría que ya elegiste no se toca.
- **Movimientos legibles, categoría por lo que explicas y avisos que abren su elemento** (0.50.0):
  - **Movimientos dentro del chat:** cada fila dice el tipo con palabras (Ingreso, Gasto, Transferencia, Intereses, Comisión) y muestra el importe con signo, el día, la cuenta, la categoría o «Sin categoría» y si el banco lo tiene pendiente. Una transferencia muestra origen → destino y no tiene signo. El color y el icono solo ayudan. Con texto grande, el importe pasa debajo del concepto. La conversación baja hasta el final aunque la respuesta tarde en medirse, así que la última fila no queda debajo de la caja de escribir.
  - **Categoría por lo que explicas:** «El movimiento de 4.377,96 es la compra de un ordenador» propone una categoría tuya compatible. El orden de preferencia es:
    1. la que nombras;
    2. tu regla;
    3. tu aprendizaje;
    4. lo que es la cosa: un ordenador es Tecnología o Informática y, si no tienes ninguna de las dos, Compras.

    Si hay varias igual de válidas (por ejemplo «compra» → Compras y «ordenador» → Tecnología), pregunta solo entre ellas. Solo cambia la categoría: el concepto del banco se conserva salvo que pidas renombrarlo («llámalo…»). Responder «La categoría» a «¿Qué cambio?» propone la categoría o la pregunta, y no toca nada más.
  - **El intérprete no elige categorías a ciegas:** solo recibe las categorías como marcadores. Una que no nombras en la frase (ni está entre las opciones ofrecidas) se descarta, igual que se hacía al filtrar listas.
  - **Un movimiento existente por su importe:** «Y el ingreso de 4.378 € es del préstamo asociado al ordenador» encuentra el ingreso por su importe exacto, mirando primero los movimientos que se acaban de mostrar. No lo confunde con el gasto de 4.377,96 €. Lo vincula al préstamo que nombras sin crear otro ingreso ni otro plan, y nunca lo registra como una cuota devuelta. Si el préstamo ya tiene su dinero, lo dice. Una lectura del intérprete como «editar movimiento» que solo dice qué es el movimiento (préstamo, cuota) se trata como tal.
  - **«Ver» en «Cargo previsto»** abre ese vencimiento de esa operación programada, no la pestaña Cuentas. Muestra:
    - importe, tipo, fecha, cuenta o cuentas, categoría, estado y repetición;
    - el movimiento ya registrado, si existe;
    - los que pueden ser él, para vincularlos («Es este»).

    Puedes registrarlo (con su id estable: nunca dos veces), omitir esta vez o editar o desactivar el cargo. Abrir el aviso no registra nada. Si el cargo se borró, lo explica, y un vencimiento ya registrado deja de avisarse. El aviso «1 cuenta sin actualizar» abre esa cuenta.
- **Recorrido completo de una operación en el chat** (0.49.0):
  - **Cuenta por su nombre o por su banco.** «en <banco>» elige la cuenta de ese banco. Si hay varias, una de valores no recibe un gasto o un ingreso del día a día. Si siguen quedando varias, pregunta solo por esas y las muestra como «Banco · cuenta». El banco también se cambia por un marcador antes de salir del teléfono. Una cuenta dicha nunca aparece como «la que sueles usar».
  - **Corregir lo que se está preparando.** «Ponle categoría Compras», «el de 99 € de la freidora, en Compras» o «mejor en ocio» corrigen el borrador abierto: mismo identificador, sin apartarlo y sin cambiar importe, cuenta, concepto ni fecha. Solo se edita un movimiento guardado cuando se nombra otro (otro importe, otro día o uno de la lista).
  - **Apartar y recuperar** conserva la última versión del borrador, con sus correcciones. Dos operaciones con el mismo concepto no se mezclan.
  - **«Corregir» abre el mismo borrador en el formulario**, con el mismo identificador, y no lo descarta. Al volver, dice lo que pasó de verdad:
    - si se guardó, lo dice, enlaza el movimiento y muestra los datos finales;
    - si se cerró sin guardar, la tarjeta sigue pendiente.
    Nunca se guarda dos veces, y las tarjetas antiguas no pueden confirmar una versión anterior.
  - **Estado visible en cada tarjeta:** preparado, en el formulario, apartado, cancelado, sustituido o guardado. Las que ya no valen se muestran atenuadas.
  - **«con concepto X»** se toma tal cual.
  - **Aprendizaje que no se puede escribir:** si falla al confirmar o al guardar desde el formulario, el movimiento sigue guardado y ya no se presenta como no guardado.
- **Integridad de cuotas y sincronización** (0.48.0):
  - **Cada cuota es única por plan y número, no por importe.** El pago apuntado en la app recibe un identificador derivado del plan y del número: una confirmación repetida, un reintento o dos dispositivos que apuntan la misma cuota dan un solo registro. No hay pagos parciales: un pago de otro importe es la cuota entera, con su diferencia. Vincular un cargo del banco a una cuota ya pagada se rechaza.
  - **Si aun así una cuota queda con dos pagos** (un cargo vinculado en un dispositivo y un pago a mano en otro), cuentan los dos en el saldo, en lo pagado y en lo pendiente, Don Bigotes avisa y el detalle de la cuota permite deshacer cada uno. No se borra nada solo.
  - **Editar el importe de un pago** conserva su cuota y recalcula la parte que es gasto.
  - **Formato del documento cifrado:** el documento financiero se sella como versión 2 y se leen la 1 y la 2. El servidor rechaza guardar una versión 1 encima de una 2, así que una app antigua no puede borrar los planes que no conoce (migración `20261127000100_finance_envelope_version.sql`).
  - **Cola local:** una cola dañada no se toma por vacía ni se sobrescribe. Se guarda una copia privada, se recuperan en orden los cambios legibles y se avisa.
  - **Errores distinguidos:** sin conexión, sesión caducada, conflicto, app desactualizada, cambio rechazado y permisos. Solo se reintentan solos la falta de conexión y el conflicto; el resto espera a que actúes, con «Reintentar».
  - **Cambio rechazado:** se suben los cambios anteriores, el rechazado y los posteriores quedan en orden, y «Revisar» permite apartarlo (se guarda en el dispositivo, no se borra) para subir el resto.
  - **Respuesta perdida:** una subida aceptada cuya respuesta no llega se reintenta sin duplicar nada.
- **Condiciones que salen de la frase** (0.47.0):
  - **Solo se traducen los marcadores enviados.** Si el intérprete inventa uno que no recibió (una categoría), no se traduce a nada.
  - **Una condición de cuenta o categoría tiene que estar en la frase** (o en la petición anterior, si se corrige). El intérprete no puede añadirla por su cuenta.
  - **Quitar una condición.** «No te he dicho vivienda» la quita y conserva el resto.
  - **Sin repeticiones.** La misma consulta pedida dos veces en una respuesta se contesta una vez.
  - **Ejemplos en las instrucciones.** El intérprete recibe ejemplos variados de cómo responder.
- **Escribir como hablas; Don Bigotes hace el resto** (0.46.0):
  - **Primero el modelo, la app valida.** Con el intérprete activado, el modelo entiende todo lo que se escribe, también las respuestas y las correcciones. Se han quitado las reglas que sustituían o corregían su lectura. La app comprueba con tus datos (que la cuenta, la categoría o el movimiento sean tuyos, que un importe corregido aparezca en la frase) y enseña lo que va a guardar. Sin intérprete (apagado, sin conexión o sin cupo), las reglas del móvil entienden frases sencillas y lo avisan. No se les añaden más casos.
  - **Nada sensible sale del teléfono** (`lib/assistant_privacy.dart`): importes (en cifras o en palabras), nombres de cuentas, tarjetas, categorías, planes y objetivos, y movimientos se cambian por marcadores antes de enviar, y se traducen al volver. Lo que se envía viaja además sellado para el Worker (`lib/assistant_crypto.dart`).
  - **Contexto para entender mejor**, siempre enmascarado: los últimos turnos de la conversación y los movimientos en pantalla («el segundo», «el de 44,53»).
  - **Relatos con varias cosas**: «Ayer pagué la cena, unos 62, y me devolvieron 20 del cine» prepara las dos operaciones y se confirman juntas.
  - **Menos preguntas**: si no dices la cuenta, se usa la que usas en la mayoría de tus movimientos recientes (3 de cada 4) y se indica en la tarjeta.
  - **Capacidades nuevas por chat**, cada una con vista previa y «Deshacer»:
    - traspasos entre cuentas propias (solo se apuntan);
    - editar o borrar un movimiento (por su posición en pantalla o por importe y día; si hay varios, se pregunta);
    - presupuestos (cada mes o solo este mes; misma lógica que el formulario, `lib/budget_edit.dart`);
    - objetivos de ahorro y lo apartado para ellos;
    - reglas de categoría.
  - **Siguen fuera**: mover dinero real en el banco, ajustes, conectar bancos y unir duplicados. Se dice y se indica dónde se hace.
- **Alcance y tarjetas al categorizar con Don Bigotes** (0.45.0):
  - **Cuántos y en qué orden**: la selección conserva la cantidad pedida («los últimos 4», «los tres más recientes», «el último», «no, solo dos»), siempre del más reciente al más antiguo y con un orden estable en el mismo día. El intérprete la devuelve en `limit` y la app la aplica después de las condiciones. Un número de movimientos nunca se lee como importe.
  - **Solo esos movimientos**: se eligen primero (sin categoría, ordenados, los N primeros) y solo con ellos se trabaja. Uno sin datos queda pendiente dentro de la selección, nunca se sustituye por otro más antiguo. Si hay menos, se dice. Sin número, se empieza por los 10 más recientes y se dice cuántos hay.
  - **Tarjetas compactas y editables**: una por movimiento, con concepto corto, fecha y cuenta, importe con signo, categoría (se puede cambiar tocándola o diciéndolo: «el de 44,53 € es gasolina») y estado. El texto completo del banco sigue en el detalle. Ya no se repite la lista debajo.
  - **Guardar**: aplica solo a los movimientos de las tarjetas que sigan sin categoría, una vez. Después informa de cuántos se han clasificado y cuántos siguen pendientes, con «Deshacer».
- **Arquitectura conversacional de Don Bigotes** (0.44.0):
  - **Capacidades en vez de frases**: el intérprete (Workers AI, Llama 3.3 70B, sin cambio de modelo) elige llamadas a capacidades de Doblón (`kind`) con sus argumentos, hasta tres en orden (`also`); la app las valida, aplica sus reglas y datos y responde con el resultado real. Nada se guarda sin confirmación, salvo las categorías con evidencia propia ya acordadas (con procedencia y deshacer).
  - **Selección de movimientos que se conserva** (`lib/assistant_selection.dart`): periodo o rango, tipo, «sin categoría», categoría y cuenta. Una aclaración (`refine`) cambia solo lo que dice. Si no se dice periodo no se impone: «sin categoría» abarca cualquier fecha y una lista general dice que muestra este mes.
  - **Categorizar desde el chat** («ponles categoría»): aplica las reglas e historial de la persona, propone en una sola tarjeta lo que sugiere el aprendizaje y solo pregunta los movimientos sin datos (importe y fecha). Nunca cambia una categoría elegida ni se aplica dos veces.
  - **Acciones no disponibles** (borrar, mover dinero): se dicen y se ofrece la alternativa; nunca se sustituyen por otra.
  - **Evaluación del modelo**: `npm run evaluate-assistant` en `BankingBackend` con 20 conversaciones ficticias (requiere `CLOUDFLARE_ACCOUNT_ID` y `CLOUDFLARE_API_TOKEN` del usuario).
- **Automatización de Don Bigotes** (0.43.0):
  - **Categorías automáticas con evidencia propia** (`lib/auto_category.dart`): tras cada descarga se asigna la categoría a los movimientos del banco sin categoría solo si hay (1) una regla de la persona o (2) su propio historial: el mismo concepto categorizado por ella al menos dos veces, siempre con la misma categoría. No es el modelo de aprendizaje automático: sus propuestas siguen en «Por revisar». Nunca se sobrescribe una categoría elegida ni se clasifica un texto genérico («Movimiento bancario») por importe o cuenta. Cada asignación guarda su procedencia (se ve en el detalle del movimiento) y se puede quitar; una quitada no se vuelve a asignar.
  - **El chat actualiza movimientos existentes**: al crear un préstamo «ya apuntado», Don Bigotes busca el ingreso de ese importe exacto (dos meses atrás), lo vincula si es uno solo o pregunta con tarjetas (fecha, cuenta e importe) si hay varios, y ofrece una categoría compatible existente, crear «Préstamo recibido» o dejarlo sin categoría. Nunca crea otro ingreso ni toca cargos por proximidad. El detalle del plan también propone vincular el ingreso.
  - **Repeticiones inequívocas**: un movimiento que el banco reenvía con otra referencia se une solo cuando hay un único candidato y la pareja no se marcó «mantener separados»; la unión conserva referencias, categoría y vínculos, queda registrada y se puede deshacer. Los casos dudosos siguen en «Revisar y unir»; las dos patas de una transferencia propia no se tratan como duplicado.
  - **Cortesía**: «Gracias», «vale» o «perfecto» reciben una respuesta breve y conservan el borrador abierto.
- **Integridad de los movimientos del banco** (0.42.0):
  - Un movimiento contabilizado que el banco vuelve a enviar con otra referencia en una descarga posterior (mismo día, importe y concepto, y la referencia antigua ya no figura en la descarga) se reconoce como el mismo registro y guarda las dos referencias: no se suma dos veces. Dos operaciones iguales que el banco sigue enviando por separado siguen siendo dos.
  - Los duplicados que ya se hubieran guardado así se proponen en «Revisar y unir» (y en un aviso de Don Bigotes) con su efecto en el saldo, y solo se unen al confirmarlo; la unión conserva ambas referencias y se puede deshacer.
  - Una retención que el banco contabiliza con otra referencia deja de descontarse del disponible cuando llega el cargo definitivo del mismo importe y concepto (hasta tres días después).
  - Las reglas de categoría de la persona se aplican al importar, como en la app del iPhone. Sin regla, y cuando el banco solo envía importe y fecha, no se inventa categoría.
  - El dinero de un préstamo vinculado a su plan (`loan-received:<plan>`) no cuenta como ingreso del día a día; lo pagado con él sigue siendo gasto, y las cuotas, con «ya apuntado», no lo cuentan otra vez.
  - Don Bigotes puede clasificar y vincular movimientos que ya existen («el ingreso de X € es el dinero del préstamo», «el cargo de X € fue gasolina», «ese cargo es la cuota»): los busca, pregunta solo lo que falta y prepara un cambio de ese mismo registro (o el compromiso del préstamo, si no existía), con vista previa, confirmación y deshacer. Nunca crea otro ingreso, gasto ni préstamo.
- **Pagos a plazos** (0.37.0, `lib/installments.dart`, `lib/screens/installments_screen.dart`): Cuentas › «Pagos a plazos». Una compra a plazos, un préstamo u otro pago fraccionado con su calendario, seguido aparte (no es un periódico sin fin ni un presupuesto):
  - alta sencilla: primero el tipo; después nombre, importe total pendiente, número de cuotas, primer vencimiento (obligatorio, nunca se supone) y cuenta; cuota acordada e intereses o comisiones opcionales (si el total ya los incluye no se suman otra vez y no se calcula ninguna condición financiera). Sin cuota acordada el total se reparte en cuotas iguales y la última lleva los céntimos que sobran: 4.378 € en 12 son 11 cuotas de 364,83 € y una de 364,87 €, exactamente el total. El calendario se revisa antes de guardar;
  - pregunta si la compra o el dinero del préstamo ya están apuntados: si lo están, las cuotas los devuelven y solo cuenta como gasto su parte de intereses y comisiones (escrita en el enlace del pago, `installment:<plan>:<n>:<parte de gasto>`); si no, cada cuota es gasto del mes en que se paga. Nunca dos veces en gasto ni presupuestos, y el saldo baja una vez;
  - planes empezados antes de usar la app: las primeras cuotas se marcan pagadas sin inventar movimientos;
  - detalle: total, pagado, pendiente, X/N pagadas, próxima cuota y fecha, cómo cuenta y el calendario con el estado de cada cuota (pagada antes, pagada, vencida, pendiente). Cada cuota pagada es un movimiento normal enlazado por su `externalID`; registrar un pago a mano, deshacerlo (se borra el apunte a mano; un cargo del banco solo se desenlaza), confirmar un cargo del banco compatible (misma cuenta, ±10 % de importe y ±10 días: se propone, nunca se enlaza solo), editar, archivar y borrar (los pagos se conservan);
  - un pago de otro importe (adelantado, distinto) no redistribuye el resto: se avisa y se muestra cómo quedaría el calendario antes de aplicarlo;
  - un pago apuntado a mano y el cargo del banco que llega después (hasta 7 días): se propone como el mismo pago, sin duplicarlo;
  - previsión: cada cuota abierta es un pago confirmado en su fecha (una vencida, hoy); un periódico del mismo pago se señala al crear el plan (con opción de pausarlo) y en la previsión cede ante la cuota; los pagos de cuotas no cuentan como patrones del historial ni gasto variable;
  - Don Bigotes avisa solo de incidencias (cuota vencida, cargo del banco por confirmar, calendario descuadrado) y abre el plan o la cuota; Inicio no cambia;
  - en la nube viaja con las finanzas (`installmentPlans`, tabla `finance_installment_plans`, migración `20261125000100_installment_plans.sql`, con RLS por persona); en invitados, dentro del sobre cifrado. Tras la migración, un guardado de la app Swift antigua del administrador, que no conoce la lista, se rechaza en lugar de borrar los planes.
- **Presupuestos:**
  - detalle de cada presupuesto (0.33.0, `lib/screens/budget_detail.dart`): al pulsarlo, el mes consultado con límite (y lo arrastrado del mes anterior aparte), consumido y restante o exceso, y los movimientos que lo consumen agrupados por día, con fecha, concepto, cuenta e importe; un pago en parte cubierto por una reserva muestra el total y lo que consume. Usa la misma regla que el cálculo (`FinanceCalculator.countsInBudget` y `budgetContributions`): gastos y comisiones de la categoría con fecha en ese mes, de todas las cuentas, sin transferencias; la suma coincide siempre con el gasto del presupuesto. Cada movimiento abre su detalle y una edición actualiza detalle y resumen a la vez; «Editar presupuesto» en la barra superior;
  - límite solo de este mes o de todos los meses (guardar o arrastrar lo que sobra);
  - gasto sin presupuesto;
  - objetivos de ahorro, a mano o siguiendo el saldo de una cuenta.
- **Previsión** (rediseñada en 0.34.0, `lib/forecast.dart`, `lib/forecast_store.dart`, `lib/screens/forecast_screen.dart`; se abre con «Ver previsión» en el resumen del mes de Inicio y desde los avisos de Don Bigotes):
  - al entrar, la previsión base: Don Bigotes resume en una o dos frases lo que sale del cálculo y señala fechas (ingreso esperado, mínimo de disponible, posible descubierto, colchón) que se abren con su explicación;
  - «¿Cuánto tendré el…?»: dinero libre (saldo menos reservas) y saldo total en una fecha (fin de mes por defecto, o la que se toque en la gráfica o se elija), con lo que lo explica desde hoy: ingresos, pagos previstos y gasto variable estimado, y qué parte es segura (apuntado o periódico) y cuál estimada;
  - gráfica con el dinero libre real de los últimos 30 días (reconstruido desde el saldo de hoy con los movimientos reales), la línea prevista discontinua, «Hoy» marcado, los ingresos como puntos verdes y el saldo total como línea fina; 30, 60 o 90 días y por cuenta;
  - ingresos: las recurrencias confirmadas; lo que se repite cada mes en el historial (agrupado sin números, meses ni palabras de relleno del concepto) se propone para revisar («¿Cuento con él?») y nunca duplica un pago periódico; los ingresos sin día o importe fijos no se cuentan y se indican; si no hay ingresos previstos, se avisa de que la previsión no es fiable y se puede añadir un ingreso previsto solo para la previsión (no crea movimientos);
  - sin dobles cuentas: el movimiento real (también uno apuntado con fecha futura) sustituye a su previsión aunque llegue unos días antes o después; un presupuesto solo añade lo que deja libre; lo repetido no se estima si ya hay un pago periódico parecido;
  - «Lo que viene», datos de partida (saldo del banco, indicado a mano o calculado, con su fecha y límites) y supuestos editables (botón de ajustes);
  - simulaciones, aparte al final («Simular una decisión»): compra puntual (también con una reserva), gasto mensual, cambio o retraso de un ingreso y aportación a una reserva, comparadas con la base sin mezclarse;
  - todo se calcula con reglas fijas en el dispositivo, sin aprendizaje automático ni servicios externos; supuestos, ingresos previstos y simulaciones se guardan solo en el dispositivo (`forecast-<usuario>.json`), no crean movimientos ni enseñan a la IA, y se borran al cerrar sesión. Aún no se comparten entre dispositivos.
- **Ajustes:**
  - Mis bancos: conectar, actualizar, revisar coincidencias con lo apuntado y desconectar;
  - categorías, reglas de categorización, cargos y aportaciones periódicas (se apuntan solos al abrir), y bancos y entidades;
  - apariencia, ocultar importes, Don Bigotes y bloqueo;
  - importar CSV, exportar CSV y copia de seguridad (guardar y restaurar).
- **Don Bigotes:** en la barra superior. Dormido si no hay nada y con un número si hay avisos: revisión, posibles traspasos, cargos próximos, cuentas sin actualizar, pagos que no llegan del banco y, desde la 0.32.0, una cuenta que podría quedarse sin saldo para un cargo previsto o el disponible por debajo del colchón en los próximos 30 días (abre la previsión en ese día y cuenta). Señala, nunca aconseja ni mueve dinero.
- **Sin conexión:** copia local y cola de cambios; se suben sobre la copia más reciente de la nube.
- **Inteligencia artificial** (`lib/learning.dart`, los mismos tres modelos y umbrales que el iPhone):
  - propone la categoría a partir del concepto, en el formulario, en «Por revisar» y al importar un CSV;
  - cuando la IA no tiene propuesta, reconoce cerca de 1.000 cadenas presentes en España (supermercados, restaurantes, gasolineras, ropa, hoteles…) con el catálogo de marcas de OpenStreetMap (`lib/brand_catalogue.dart`, generado con `tool/brand_catalogue.py`). Nunca cambia una propuesta de la IA ni actúa en Bizum, transferencias, devoluciones o nóminas; el iPhone hace lo mismo con los casos comunes de `Tests/Fixtures/brand_lookup_cases.json`;
  - reconoce aportaciones a inversión, Round up y Saveback en los movimientos del banco («Reconocimiento de inversión» en el detalle), con las condiciones de la tarjeta;
  - repite una corrección que has hecho varias veces (tipo, categoría y cuenta de destino) solo después de comprobar que acertó en meses posteriores; se puede desactivar y deshacer, y deshacerla también enseña;
  - lo aprendido se comparte entre el iPhone y el Android a través de la nube privada de la persona (tabla `finance_learning`, contrato en `CloudBackend/learning-contract.md`). En el móvil se guarda como `learning-<usuario>.json` y se combina con la nube al abrir la app y unos segundos después de cada cambio. Ajustes → Inteligencia artificial muestra cuánto ha aprendido.
- **Lo que comunica el banco** (`lib/bank_activity.dart`):
  - saldo contable y disponible, retenciones y pendientes en el detalle de la cuenta, con el saldo tras retenciones;
  - pendientes del banco en Movimientos y aviso de Don Bigotes de «cargos en camino»;
  - en Mis bancos, los últimos apuntes recibidos de cada cuenta y los que el banco envió con otro estado (cancelados, informativos…);
  - se guarda solo en el dispositivo durante 7 días y se borra al cerrar sesión.
- **Aún no** respecto al iPhone: el equivalente a Apple Pay, que en Android sería leer avisos de pago con permiso.

## Reglas compartidas con el iPhone

`lib/finance.dart` repite las reglas de `FinanceCalculator.swift` y `ReservedLedger.swift`. `test/finance_test.dart` comprueba los mismos casos ficticios que `Tests/FinancialLogicCheck.swift`. Si cambia una regla en Swift, hay que cambiarla aquí también.

## Compilar

El workflow «Comprobar app Android»:
1. comprueba el manifiesto (nombre «Doblón», internet, vuelta del banco) y el icono;
2. analiza el código;
3. pasa las pruebas;
4. compila un APK y lo publica como artefacto **Doblon-Android-APK**.

El APK va firmado con la clave de depuración de Flutter: se instala directamente en el móvil, pero no sirve para Google Play.

Con Flutter instalado en local: (las carpetas `android/` e `ios/` ya están en el repositorio)

```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --release
flutter run
```

## Datos de terceros

- **Name Suggestion Index** de OpenStreetMap (marcas y su tipo de comercio): © name-suggestion-index contributors, licencia BSD 3-Clause. Texto en `third_party/name-suggestion-index/LICENSE.md`.

## Privacidad del repositorio

El repositorio es público para usar las comprobaciones y compilaciones de GitHub Actions. Por eso:

- el código y las pruebas usan solo datos ficticios; las pruebas no acceden a finanzas reales;
- los datos personales (exportaciones, copias de la app, hojas de cálculo, extractos, claves y configuración personal del servidor bancario) quedan fuera del repositorio y del seguimiento de Git (`.gitignore`);
- `Tools/privacy_check.py` revisa en cada PR y en `main` (workflow «Comprobar privacidad») que los archivos versionados no contengan claves privadas, tokens que no sean públicos, correos de proveedores personales, IBAN fuera de los datos de prueba ni archivos de datos personales. Solo indica la ubicación y el tipo, nunca el valor; `--self-test` comprueba que lo detecta;
- los secretos de CI se usan solo como secretos de GitHub, sin imprimirlos ni incluirlos en artefactos. Los instalables no llevan datos personales: solo la dirección pública del servidor bancario y la configuración pública de la nube.
