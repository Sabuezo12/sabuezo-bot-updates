-- English texts added by hand after the generated dictionary (vBot/lang.lua).
RinoLang.add({
exact = {
  ["Medir memoria por modulo (recarga)"] = "Measure memory per module (reloads)",
  ["Recarga el bot midiendo cuanta memoria deja cada modulo. Se congela unos segundos al cargar.\nResultado en la consola (Memoria) y en _diagnostics/memory-modules-<personaje>.json."] = "Reloads the bot measuring how much memory each module keeps. It freezes for a few seconds while loading.\nResult in the console (Memoria) and in _diagnostics/memory-modules-<character>.json.",
  ["Memoria"] = "Memory",
  ["Buscar fuga de memoria"] = "Find memory leak",
  ["Busca que retiene las cargas viejas del bot en memoria. No congela el juego; tarda unos segundos.\nResultado en la consola (Memoria) y en _diagnostics/leak-paths-<personaje>.json."] = "Finds what keeps old bot loads in memory. It does not freeze the game; it takes a few seconds.\nResult in the console (Memoria) and in _diagnostics/leak-paths-<character>.json.",
  ["Buscar fuga: el cliente no permite inspeccionar la memoria."] = "Find leak: the client does not allow inspecting memory.",
  ["Buscar fuga: no quedan cargas viejas en memoria. No hay fuga en este momento."] = "Find leak: no old loads left in memory. No leak right now.",
},
templates = {
  {"Cargas viejas del bot todavia en memoria: %s (esta es la carga %s). Memoria Lua: %s MB.", "Old bot loads still in memory: %s (this is load %s). Lua memory: %s MB."},
  {"Cargas viejas del bot todavia en memoria: %s (esta es la carga %s). Memoria Lua: %s MB. Para ver que las retiene: Ajustes > Buscar fuga de memoria.", "Old bot loads still in memory: %s (this is load %s). Lua memory: %s MB. To see what keeps them: Settings > Find memory leak."},
  {"Cargas viejas del bot todavia en memoria: %s (esta es la carga %s). Memoria Lua: %s MB. Cargas anteriores (de antes de este registro) vivas: %s. Para ver que las retiene: Ajustes > Buscar fuga de memoria.", "Old bot loads still in memory: %s (this is load %s). Lua memory: %s MB. Earlier loads (from before this log) still alive: %s. To see what keeps them: Settings > Find memory leak."},
  {"Buscar fuga: %s cargas viejas vivas. Recorriendo la memoria por partes...", "Find leak: %s old loads alive. Walking memory in slices..."},
  {"Buscar fuga: %s caminos a cargas viejas (%s objetos revisados%s). %s", "Find leak: %s paths to old loads (%s objects checked%s). %s"},
  {"Memoria Lua tras cargar: %s MB. Lo que mas deja: %s", "Lua memory after loading: %s MB. Biggest: %s"},
},
})
