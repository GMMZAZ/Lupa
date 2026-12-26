# Lupa 2.5.6 para macOS

Explorador y buscador local de archivos. Compilado para Apple Silicon con firma local. La carpeta de instalación es `~/Applications/Lupa.app`. [Descargar Lupa 2.5.6](https://raw.githubusercontent.com/GMMZAZ/Lupa/main/Lupa-2.5.6-macOS-arm64.zip).

![Búsqueda de electromagnetismo en dos carpetas de prueba](Global.png)

## Novedades de 2.5

![Dos paneles y vista previa con archivos de prueba](Paneles.png)

| Lo que quieres hacer | Dónde está |
| --- | --- |
| Abrir una carpeta durante un arrastre | Suelta sobre el centro del icono o el nombre cuando se abra la tapa. Mantén la selección 0,6 s para entrar. Espera sin mover el puntero para soltar en la carpeta recién abierta. |
| Ver hasta cuatro carpetas | Elige 1, 2, 3 o 4 paneles en el botón de división de la barra superior. Con tres puedes poner el principal arriba o a la izquierda. Con cuatro se forma una cuadrícula de 2 × 2. Pulsa en un panel y elige su carpeta desde su cabecera o la barra lateral. También puedes usar clic derecho → **Abrir en un panel nuevo**. El buscador superior trabaja sobre el primero. Los demás muestran los hijos directos. |
| Mover archivos | **⇧⌘M** abre el buscador de destinos. Escribe, comprueba la ruta y pulsa Intro. Con las flechas puedes cambiar el destino. También puedes arrastrar a una carpeta o al fondo del otro panel. |
| Agrupar elementos | **⌥⌘G** crea una carpeta con los elementos seleccionados de una misma ubicación. |
| Extraer contenido | Clic derecho en una carpeta o **… → Extraer archivos de subcarpetas aquí**. Reúne los archivos normales de subcarpetas en el primer nivel. Respeta las exclusiones y omite paquetes, enlaces, ocultos y descargas incompletas reconocidas. Conserva los directorios. |
| Renombrar varios elementos | **⇧⌘R** permite numerar, sustituir texto, añadir prefijo o sufijo y sugerir nombres. Se respetan las extensiones y los nombres repetidos se numeran. |
| Ver el elemento seleccionado | **⇧⌘P** abre el inspector lateral. Sigue la selección de cada panel con Vista Rápida de macOS. |
| Cambiar el aspecto de carpetas | Clic derecho → **Personalizar carpetas**. Elige color, símbolo o emoji. El diseño se guarda por ruta en Lupa. Se actualiza al mover desde Lupa, pero puede perderse si se cambia la ruta en otra aplicación. |

**⌘,** abre Personalizar Lupa. Puedes elegir un color personalizado que se adapta al contraste, aspecto claro u oscuro, intensidad del fondo, tamaños, columnas visibles, vista compacta, favoritos y herramientas. En Distribución puedes colocar el buscador, ocultar barras, cambiar el ancho de la vista previa y elegir paneles horizontales o apilados. Arrastra el separador para redistribuir el espacio.

![Preferencias de aspecto](Preferencias.png)

### Operaciones en lote

Antes de agrupar, extraer o renombrar puedes ver el resultado. Si detecta cambios desde la revisión, Lupa omite las operaciones afectadas y muestra un aviso. El resto puede completarse. **Historial → Deshacer** devuelve los elementos movidos si sus rutas siguen disponibles. Al deshacer una agrupación, Lupa quita la carpeta creada únicamente si sigue siendo la misma y está vacía.

### Inteligente

Entra en una carpeta y abre **Herramientas → Inteligente** en la barra lateral. Elige el análisis y pulsa **Analizar**. También puedes cambiar el destino del análisis con **Elegir…**.

- **Espacio** dibuja las principales carpetas y archivos por tamaño lógico. Pulsa una carpeta para entrar. Las cifras no equivalen a espacio recuperable.
- **Fotos similares** compara versiones pequeñas por proporciones, color y cambios de luminosidad. Puede omitir fotos o sugerir dos distintas. Revisa ambas antes de decidir. Para archivos idénticos usa **Duplicados**.
- **Capturas** busca nombres habituales de macOS. **Instaladores** filtra imágenes DMG y paquetes ordinarios PKG y MPKG por antigüedad. Indica si el nombre se parece al de una aplicación instalada. No puede determinar si el instalador sigue siendo necesario.
- **Vacías** comprueba también los elementos ocultos antes de proponer y antes de enviar a la Papelera.
- **Escritorio** propone carpetas por tipo para archivos sueltos. Puedes activar la revisión al abrir Lupa y cada hora mientras esté en ejecución. Viene desactivada. Revisa y confirma qué mover.
- La limpieza requiere selección y confirmación. Usa la Papelera y el historial de Lupa.

El buscador de destinos sugiere ubicaciones según extensiones y palabras de movimientos anteriores. Se basa en el historial local, sin entrenamiento externo. Desactívalo en **Personalizar → Comportamiento**. Los nombres sugeridos desde **Renombrar en lote** se basan en el texto extraíble, el tema o un encabezado. Si falta información, se propone una etiqueta con la fecha de modificación.

## Permisos

Abre **Lupa → Permisos de Lupa → Solicitar permisos…** para comprobar la lectura de las carpetas personales, solicitar la automatización de Finder y activar el control de ventanas mediante Accesibilidad. Las unidades externas y los volúmenes de red pueden pedir permiso al usarlos. El acceso completo al disco se activa en Ajustes del Sistema con la confirmación del usuario. Abarca datos privados como correo y mensajes. Después de actualizar esta copia con firma local, macOS puede pedir autorización de nuevo.

## Clasificar por tema

En **Clasificar por tema → Mis temas** hay nueve categorías adicionales a las asignaturas. Puedes configurar Facturas, Viajes, Trámites, Trabajo, Casa, Salud, Proyectos, Manuales y Recetas, o añadir otras. Introduce expresiones separadas por comas y, si quieres, elige una carpeta existente. Al quitar una regla que personaliza una categoría incluida, vuelve a aplicarse la regla predeterminada. Las coincidencias pueden ser aproximadas. Comprueba los destinos.

En **Herramientas → Clasificar por tema**, Lupa propone nombres y destinos para documentos sueltos que llegaron a Descargas en los últimos siete días. Comprueba los archivos al abrirse y cada 30 segundos, y deja reposar los cambios al menos 30 segundos. Busca carpetas de la asignatura en Documentos, incluidos niveles como Documentos/Batxi/Física. Si hay varias, deja que elijas. Puede proponer una carpeta nueva si falta.

Las propuestas se revisan antes de mover. Conservan los nombres informativos y la extensión. Puedes editar el nombre, cambiar la carpeta y desmarcar archivos. La clasificación usa el texto local, con un modelo del sistema como apoyo si está disponible. Con el ajuste OCR activado, también puede leer las primeras páginas escaneadas de un PDF. Los documentos cuyo tema no esté claro se quedan en Descargas y se pueden ordenar manualmente. La organización por tipos después de 24 horas reserva para esta revisión los documentos que puede leer por tema.

## Vista rápida e información

Sobre un archivo en lista o cuadrícula, usa el gesto de consulta configurado en los ajustes del trackpad, con tres dedos o clic fuerte. También puedes pulsar espacio o ⌘Y sobre la selección. Esc cierra la vista previa.

Con clic derecho → **Obtener información** o ⌘I puedes consultar la ficha de un elemento y copiar su ruta. La ficha es de lectura. Incluye los datos disponibles para el tipo de archivo y los permisos POSIX. El tamaño de una carpeta se calcula en segundo plano sumando los tamaños lógicos de sus archivos, sin seguir enlaces simbólicos.

## Aplicaciones

Las utilidades aparecen directamente en Aplicaciones. Si ya hay una app con el mismo nombre de archivo, se muestra la del nivel superior. Duplicados sigue comparando las instalaciones de todas las rutas por su identificador.

## Iconos de aplicaciones y carpetas

En lista y cuadrícula, cada aplicación muestra el icono que proporciona macOS. Apenas asoma el borde de una hoja blanca horizontal de las carpetas que contienen algún archivo o subcarpeta visible. Si solo hay elementos ocultos, la hoja aparece al activar ⇧⌘. Si Lupa no puede comprobar el contenido, muestra una interrogación.

![Carpetas con y sin elementos visibles](Carpetas.png)

## Arrastrar archivos y carpetas

Puedes arrastrar una selección de archivos o carpetas sobre una carpeta en lista o cuadrícula, o sobre un destino de la barra lateral, incluidos los favoritos y discos externos. Suelta cuando el destino se resalte. El traslado queda agrupado en Historial para deshacerlo. «Todo el Mac», «Recientes» y las herramientas son vistas de Lupa.

## Mover fotos a otra carpeta

En una carpeta que mezcle fotos y otros elementos, pulsa **Seleccionar fotos** en la barra inferior. Elige **Mover a** y la subcarpeta de destino. También puedes arrastrar una de las fotos seleccionadas sobre la carpeta, en lista o en cuadrícula. Se seleccionan las imágenes del primer nivel. Los vídeos y archivos auxiliares como los .AAE quedan fuera.

Con el filtro **Imágenes** activo, pulsa **Seleccionar todas** o ⌘A. **Mover a** conserva los accesos a las subcarpetas aunque el filtro las oculte. Muestra las primeras 40 y permite elegir cualquier otra con **Otra carpeta…**. Cuando hay una búsqueda escrita, ⌘A selecciona el texto si el cursor sigue en el buscador.

Cada traslado se deshace como un grupo con ⌘Z o desde **Historial**. Lupa conserva los archivos con nombre repetido añadiendo un número al que llega. Si una ubicación original está ocupada al deshacer, se conservan los movimientos pendientes para reintentarlos.

## Todo el Mac y barra lateral

**Todo el Mac** busca por nombre y contenido en la carpeta personal, Aplicaciones, las aplicaciones del sistema, /Users/Shared, iCloud Drive y las carpetas disponibles de proveedores de nube de CloudStorage. Los archivos que solo están en la nube pueden aparecer por nombre. El índice local omite las ubicaciones inaccesibles, la Biblioteca del usuario salvo los proveedores mencionados, el interior de las aplicaciones y las ramas de desarrollo indicadas más abajo. Este alcance evita recorrer el sistema operativo y los directorios privados de otros usuarios.

- Desde una búsqueda de carpeta, pulsa **Todo el Mac** para ampliarla. El botón contiguo vuelve a la carpeta y conserva la consulta. La barra rápida busca en la ubicación activa.
- Usa **Incluir carpeta…** para ampliar la búsqueda a otras rutas, incluidos discos externos. Se detectan las unidades montadas visibles sin indexarlas automáticamente. En el menú de opciones puedes quitar ubicaciones adicionales y excluir carpetas. Quitar una ruta adicional que también está dentro de la carpeta personal no la excluye. Usa **Excluir una carpeta…** para eso.
- Arrastra el separador de la barra lateral para cambiar su ancho. Se recuerda la preferencia. Con un doble clic vuelves al ancho inicial.
- La barra muestra Todo el Mac, Recientes, AirDrop, los favoritos visibles, Imágenes, las herramientas y los discos externos conectados. Los accesos ocultos no cambian el alcance de búsqueda. Usa ⌘O para ir a cualquier carpeta.
- **Recientes** muestra hasta 250 archivos por fecha de modificación. La estrella de la barra superior administra los favoritos de Lupa. Los favoritos de Finder se consultan en modo de lectura al abrir o activar la app.
- En lista, arrastra desde el margen o el espacio libre junto a un nombre para seleccionar filas. En cuadrícula, empieza en el espacio entre elementos y dibuja un rectángulo. Arrastrar directamente desde el icono permite llevar el archivo a otra aplicación. La barra inferior muestra el total seleccionado.
- Para crear una carpeta o pegar archivos, elige primero un destino físico. Desde una colección virtual, **Organizar** abre la revisión de Descargas.
- Si no hay una ubicación guardada, Lupa abre **Todo el Mac** y espera la primera búsqueda para iniciar la lectura. Si ya hay una ubicación guardada, la conserva.

## Primeros pasos

1. Elige **Todo el Mac** o entra en una carpeta concreta. Lupa muestra sus hijos directos. Al escribir, busca también en las subcarpetas.
2. Espera a que termine el primer índice si necesitas buscar dentro de documentos. Puedes seguir navegando mientras se procesa. La barra inferior indica el progreso.
3. Prueba `fisca`, `apuntes de física`, `electromganetismo` o `tipo:pdf electromagnetismo`. Puedes limitar la consulta a los nombres o al texto desde el buscador. **Exacto** busca el nombre completo con extensión y conserva la tolerancia a tildes y mayúsculas.
4. Si el resultado viene del texto de un PDF, Intro abre la vista de la página correspondiente. En los demás casos se abre la aplicación predeterminada o se entra en la carpeta. ⌘Intro revela el archivo en Finder.

## Lupa rápida y Siri

Pulsa **⌥Espacio** mientras Lupa esté en ejecución. Puedes deshabilitar el atajo en el menú de los tres puntos. Si otra app ya lo utiliza, abre Lupa y pulsa **⌘K**. Usa las flechas, Intro, ⌘Intro para ver la búsqueda completa o Esc. Si cierras la ventana con el atajo o la organización automática activados, Lupa sigue en ejecución. Sal con ⌘Q.

- Prueba «busca los PDF de ayer», «las imágenes de esta semana», «archivos de más de 100 MB» o `tipo:png`. Las fechas se refieren a modificaciones. La palabra «descargué» utiliza la fecha de incorporación a la carpeta cuando se conoce. La búsqueda se limita a la ubicación activa.
- Las órdenes reconocidas incluyen «abrir Descargas», «buscar duplicados», «archivos pesados», «organizar descargas», «abrir Safari», «pon esta ventana a la izquierda», «centrar ventana», «convierte esto a JPG» y «cierra todo excepto VS Code». Esta última muestra una confirmación con las aplicaciones y solicita el cierre normal. No fuerza la salida. Los nombres de aplicaciones admitidos están definidos en Sources/Commands.swift.
- Las órdenes de ventana pueden pedir permiso de Accesibilidad. La conversión a JPG, PNG o PDF parte de la selección de Lupa o, si Finder estaba activo al abrir la barra, de su selección mediante el permiso de Automatización. Cada imagen genera una copia.
- El botón de destellos reformula solo el texto escrito mediante el modelo local de Apple si está disponible. Revisa la sugerencia y pulsa Intro para aceptarla. El resto de funciones de búsqueda no requiere Apple Intelligence.
- Abre [Buscar en Lupa.shortcut](Buscar%20en%20Lupa.shortcut) y confirma la importación en Atajos. Si macOS lo solicita, autoriza abrir Lupa. Di «Siri, Buscar en Lupa» y responde a la pregunta. Siri y Atajos dependen de la configuración de Apple. Siri puede procesar peticiones en la nube.
- El atajo envía una búsqueda mediante `lupa-guim://buscar?q=electromagnetismo`. La vía externa se limita a búsquedas. Si necesitas recrear el atajo, añade **Solicitar entrada** de texto, **Codificar URL** sobre esa entrada, **URL** con `lupa-guim://buscar?q=` y la variable codificada, y **Abrir URLs**. El código de App Intents se incluye para una futura compilación con extracción de metadatos de Xcode. La compilación de línea de comandos utiliza el atajo.

## Explorar y ordenar

- Pulsa **Ordenar** en la barra de filtros o haz clic derecho en un archivo y elige **Ordenar por**. Cada panel permite ordenar por nombre, fecha de modificación, tamaño o tipo. Pulsa la flecha junto a **Ordenar** para alternar entre orden ascendente y descendente. El modo automático muestra primero las carpetas y usa la relevancia al buscar.

- ⌘O elige carpeta, ⌘F enfoca el buscador, ⌘R actualiza, ⇧⌘. incluye archivos ocultos, ⌘↑ sube un nivel. Para ir atrás o adelante usa las flechas de la barra superior o ⌘[ y ⌘].
- ⌘T abre otra pestaña de la ubicación actual. ⌘W cierra la pestaña o la ventana. ⌘1 muestra la cuadrícula, ⌘2 la lista.
- Pulsa la miniatura o el nombre para seleccionar. En las dos vistas usa ⌘clic o ⇧clic para seleccionar varios elementos. Pulsa espacio o ⌘Y para previsualizar. El menú contextual permite cambiar nombres, mover, copiar, convertir imágenes o enviar a la Papelera.
- Con la lista enfocada usa ⌘C, ⌘V, ⌥⌘V para mover al pegar, ⌘Borrar para enviar a la Papelera o ⇧⌘N para crear una carpeta. Las copias y conversiones añaden un número si el nombre existe.
- **Organizar** propone mover los archivos del primer nivel a subcarpetas de la misma ubicación. Elige las categorías y revisa los movimientos. La opción automática viene desactivada. Si la activas, se revisa Descargas al iniciar Lupa y cada hora mientras esté abierta. Solo se mueven archivos incorporados después de activarla que lleven más de 24 horas en la carpeta y sin modificaciones. Se omiten extensiones temporales comunes.
- **Duplicados** agrupa las aplicaciones por identificador y muestra sus versiones y ubicaciones. En Aplicaciones incluye también las instalaciones del sistema y del usuario. Puedes mostrarlas en Finder. Para los archivos normales, compara datos por tamaño y SHA-256, propone conservar el más antiguo según la fecha de modificación y comprueba la igualdad otra vez antes de enviar una copia a la Papelera. La decisión es manual. **Más pesados** lista los 100 archivos más grandes.
- **Historial** guarda hasta 200 operaciones. Un traslado de varios archivos ocupa una entrada. Puedes deshacerlos si la ruta original está libre y el archivo sigue accesible y reconocible. Las copias, conversiones y carpetas creadas de forma independiente quedan fuera de Deshacer. Una operación por lotes puede terminar parcialmente si hay errores.

## Alcance e índice

Los índices de SQLite almacenan nombres, rutas y texto extraído en `~/Library/Caches/local.guim.Lupa/Index-v2`, sin cifrado adicional. Cada ubicación y combinación de ajustes tiene su caché. Los datos no se envían a una API de búsqueda. Las preferencias y el historial de rutas se guardan por separado. El menú de opciones permite excluir carpetas o borrar todos los índices. Olvidar la carpeta solo olvida la ubicación activa. Excluir una carpeta elimina los índices anteriores antes de reconstruir el actual. El historial se borra desde su propia pantalla.

- El primer análisis recorre la ubicación y sus subcarpetas. El siguiente reutiliza el texto si coinciden tamaño y fechas. Los avisos de archivos de macOS se agrupan para actualizar las carpetas afectadas. Al cambiar de ubicación, reabrir o pulsar ⌘R se vuelve a revisar la estructura.
- No se recorren paquetes, enlaces simbólicos, la Biblioteca del usuario desde la carpeta personal ni ramas como node_modules, .git, .build y DerivedData. En la raíz del sistema y algunas ubicaciones generales solo se muestran los hijos directos. Los permisos y la disponibilidad local de iCloud condicionan la lectura.
- El buscador prioriza nombres. Para palabras de al menos cuatro letras admite una edición o transposición cercana. Las búsquedas de contenido reúnen términos de una misma página de PDF o del texto extraído de un documento. La corrección aproximada y la separación de palabras son heurísticas. Hay un límite de 2.500 coincidencias de páginas por consulta interna. No es una búsqueda semántica general.
- Se extrae texto de PDF con permiso de copia (hasta 150 MB, 500 páginas y unos 4 MB de texto), texto y RTF (4 MB), código (1 MB), XML de Word, PowerPoint, cadenas compartidas de Excel y OpenDocument (32 MB de archivo, con límites de descompresión). No se garantiza extraer todo el contenido de documentos complejos. Los formatos sin extractor, como Pages, siguen buscándose por nombre.
- El OCR opcional usa Vision para imágenes compatibles de hasta 32 MB y páginas de PDF sin texto. Puede tardar más y cometer errores. No se activa de forma predeterminada.

## Compilación y pruebas

Con las herramientas de línea de comandos instaladas en este Mac, ejecuta `./build.sh`. Verifica la firma local en una copia extraída del ZIP. `./test.sh` prueba el motor con datos sintéticos, un PDF de dos páginas y actualizaciones de SQLite. `./test-window.sh` comprueba la interfaz y FSEvents en la sesión gráfica con datos temporales. También comprueba los iconos de las aplicaciones instaladas sin abrirlas. `./test-photos.sh` verifica los clics sobre portadas, la selección, los destinos de arrastre y el traslado reversible de 952 fotos sintéticas. Para verificar OCR y la extracción de Word utiliza `./test-formats.sh`.

Ejecuta `./test-workspace.sh` para probar categorías, operaciones en lote, detección local y las vistas de personalización en una sesión gráfica. Las pruebas utilizan archivos sintéticos.
