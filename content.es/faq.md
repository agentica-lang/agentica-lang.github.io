---
title: Preguntas frecuentes
weight: 4
description: Preguntas frecuentes sobre Agentica, el lenguaje con tipos estáticos para agentes de IA y humanos, y por qué está hecho así.
source_hash: "c291748471f8"
---

# Preguntas frecuentes

## 1. ¿Qué es Agentica?

Un lenguaje de programación de propósito general, con tipos estáticos, diseñado para agentes de IA y humanos. Fácil de escribir, predecible al ejecutarse y diseñado pensando en la concurrencia.

## 2. ¿Por qué crear otro lenguaje de programación?

Porque, al parecer, todavía no hemos aprendido la lección.

En serio: la mayoría de los lenguajes se diseñaron pensando en cómo los humanos escriben software. Agentica también tiene en cuenta cómo los agentes de IA lo generan, lo entienden, lo mantienen y lo depuran.

Y además... deseos reprimidos de escribir mi propio lenguaje, seguro.

## 3. ¿Por qué una VM y no código compilado?

No se escribe un compilador así como así.

Una VM permite escribir scripts rápido, y solo se paga la compilación a bytecode.

Además, da control sobre la ejecución, la concurrencia, la gestión de memoria, la interoperabilidad nativa y las optimizaciones futuras, sin heredar las decisiones de diseño del runtime de otro lenguaje.

## 4. ¿Por qué la VM no está escrita en Rust?

¿Sabías que SpaceX [reescribió](https://x.com/elonmusk/status/2120088070443655190) su stack de inferencia y RL de IA en C/C++?

En fin, mira [agentica-lang/agentica-micro](https://github.com/agentica-lang/agentica-micro): una VM con menos funciones, pero en tu querido Rust (para microcontroladores, WASI y x86/arm64).

## 5. ¿Agentica quiere reemplazar a Python?

No. Python se basta solo para conservar sus propios problemas de rendimiento.

Agentica se centra en la corrección estática, el paralelismo, la simplicidad y una ejecución predecible.

## 6. ¿Por qué Agentica se parece a Ruby?

Porque la legibilidad es una virtud, no un cuello de botella.

## 7. ¿Por qué tipos estáticos, si la IA puede arreglar los errores en tiempo de ejecución?

Porque evitar un error sale más barato que pedirle a un agente de IA que lo arregle.

Sobre todo cuando pagas por token.

## 8. ¿Por qué valores inmutables?

La inmutabilidad hace que razonar sobre programas concurrentes sea más fácil, tanto para humanos como para agentes de IA.

El estado mutable compartido es una forma maravillosa de descubrir bugs que desaparecen cuando intentas depurarlos.

## 9. ¿Agentica tiene un GIL?

No hay un cerrojo global del intérprete que serialice la ejecución de todas las tareas de Agentica. Las tareas pueden ejecutarse en paralelo en varios núcleos de la CPU.

Pagaste por todos esos núcleos. Ya puestos, úsalos.

## 10. ¿Agentica sirve solo para construir agentes de IA?

No. Puedes construir servidores web, APIs, herramientas de línea de comandos, aplicaciones de red, servidores de juegos, herramientas de machine learning y más.

Estar diseñado para agentes de IA no significa estar limitado a aplicaciones de IA.

## 11. ¿Los humanos pueden escribir Agentica?

Sí. Los humanos tienen soporte oficial.

## 12. ¿Agentica está escrito en Agentica?

El front end del lenguaje está escrito en el propio Agentica. Compila los programas a bytecode, que ejecuta la máquina virtual.

Nos comemos nuestra propia comida de perro.

## 13. ¿Puedo usar bibliotecas existentes de C o Rust?

Sí. Agentica admite extensiones nativas, así que se pueden reutilizar bibliotecas nativas existentes en vez de reinventarlo todo.

Estamos construyendo un lenguaje de programación, no reconstruyendo la civilización.

## 14. ¿Agentica es más rápido que C?

Ese no es el objetivo.

El objetivo es dar un rendimiento útil sin obligar a los desarrolladores ni a los agentes de IA a gestionar cada detalle de bajo nivel.

"No cometas errores", más fácil para la IA.

## 15. ¿Agentica está listo para producción?

Teniendo en cuenta la batería de tests y los proyectos para evaluar su rendimiento ([agc-redis-s](https://github.com/agentica-lang/agc-redis-s), [agentica-llama-server](https://github.com/agentica-lang/agentica-llama-server), [agentica-cube](https://github.com/agentica-lang/agentica-cube), ...), yo diría que sí.

Agentica evoluciona activamente. Evalúa su madurez frente a tu carga de trabajo concreta, y espera mejoras y algún cambio incompatible de vez en cuando. No pienso cambiar la gramática pronto, pero digo "cambios incompatibles" por si acaso.

## 16. ¿Agentica sigue el principio KISS?

Sí. Una función nueva tiene que justificar su complejidad, mejor si reduce complejidad en otra parte.

Añadir diez formas de hacer lo mismo no es necesariamente progresar.

## 17. ¿Agentica se hizo con ayuda de IA?

La verdadera pregunta es: ¿Agentica tiene alguna línea escrita por un humano? (No voy a responder esta, sino la original).

Sí. Construir un lenguaje diseñado para agentes de IA sin usar agentes de IA sería una oportunidad perdida bastante curiosa.
