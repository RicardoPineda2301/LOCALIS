# TODO

## Que el bot siga las reglas de la empresa del cliente

Objetivo: que las respuestas del chat sigan siempre las convenciones del propio repositorio del cliente.
Entrenar el modelo (fine-tuning) no es práctico aquí, así que se hace con contexto (RAG), que ya usa LOCALIS.

### 1. Indexar también la documentación generada (recomendado)
- Los `.docx` generados contienen arquitectura, módulos, convenciones y patrones ya resumidos.
- Añadirlos al índice para que el bot los recupere junto con el código.
- Al cambiar el repositorio: regenerar la documentación y reindexar.
- Barato y offline; no requiere GPU extra.

### 2. Perfil del proyecto fijo en el prompt (muy recomendado)
- Resumen corto generado automáticamente por el LLM: estándares de código, estructura de carpetas, librerías
  permitidas, convenciones de nombres, manejo de errores.
- Se añade a cada consulta del chat. Es lo que más garantiza que las soluciones sigan las reglas de la empresa.

### Flujo objetivo
Instalar -> indexar -> generar documentación -> indexar esa documentación + perfil del proyecto -> el chat usa todo.

### Pendiente de revisar antes de implementar
- Cómo se construye el prompt del chat y el indexador (cuánto cambio requiere).
- La calidad de la recuperación de fragmentos importa mucho: RAG no "aprende", depende de recuperar lo correcto.

### Descartado por ahora
- Fine-tuning (LoRA): con 8 GB de VRAM obliga a modelos pequeños que razonan peor, exige datos de calidad,
  aprende mal los datos concretos y habría que reentrenar con cada cambio del repositorio.

## Pestaña "Programar" (hecha: modo casi directo con el modelo)
- Hecha una primera versión: conversación con historial, sin restringirse al repositorio.
- Pendiente: que use el perfil del proyecto y la documentación indexada para respetar las convenciones del cliente
  (ver apartado anterior).
- Pendiente: botón de copiar en los bloques de código; streaming de la respuesta (ahora llega entera al terminar).
- Límite actual: `ollama.maxTokens` (1500 por defecto) puede cortar respuestas largas; se avisa en pantalla.

## Rehacer "Diagnosticar error" como auditoría del sistema
- Idea: en lugar de pegar un error, que recorra los distintos programas del repositorio y devuelva propuestas de mejora,
  optimizaciones, vulnerabilidades, etc.
- A decidir: alcance (todo el repo o carpetas elegidas), tipos de hallazgo, formato del informe (¿otro .docx?),
  y cómo repartir el trabajo en varias llamadas al LLM (por archivo/módulo) mostrando progreso, como en la generación de documentos.
- Mantener quizá el modo actual (pegar un error) como opción secundaria.

## Pruebas pendientes
- Probar en el chat problemas de código sueltos (tipo LeetCode) para medir el nivel real de `qwen2.5-coder:14b`.
- Probar la generación de varias plantillas (la 4 Code y la 5 API tienen estructuras distintas a la de arquitectura).
- Valorar `qwen2.5:14b` (o `qwen3:14b`) si siguen saliendo muchos campos vacíos en los documentos.

## Mejoras conocidas de la generación de documentos
- El resumen del proyecto que recibe el LLM sale de pocos archivos; dar más contexto (manifiestos, esquema de BD, módulos).
- La lista "About this document" del principio es fija y sigue nombrando secciones que se eliminen.
- Tests que fallan y no son de la generación de documentos: `DocumentationTest` y `ApiServerTest` esperan 12 plantillas
  (hay 11 tras borrar `Technical Documentation.docx`), y dos de `OllamaClientTest` esperan el modelo `codellama:13b-instruct`.
