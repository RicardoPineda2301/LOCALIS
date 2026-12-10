package com.localis.rag;

import com.localis.llm.LlmClient;
import com.localis.llm.LlmClient.Message;
import com.localis.llm.LlmException;
import java.util.ArrayDeque;
import java.util.List;

/**
 * Utilidades para conversaciones de varios turnos sobre el codigo: recorta el historial para que quepa junto al
 * codigo recuperado y reescribe preguntas de seguimiento ("y eso?", "donde se llama?") en consultas autonomas para
 * el buscador.
 */
public final class Conversation {

    static final int MAX_TURNS = 10;
    private static final int MAX_HISTORY_CHARS = 6000;
    private static final int REWRITE_HISTORY_CHARS = 2500;
    private static final int MAX_REWRITTEN_CHARS = 400;

    static final String REWRITE_SYSTEM = """
            Rewrite the user's latest message into a standalone search query for a code repository using the
            conversation history.
            Resolve pronouns and implicit references ("it", "that method", "the second step", "ese fichero", etc.)
            by naming the exact files, classes, methods, tables or concepts discussed earlier.
            If the latest message is already self-contained or changes the topic, keep it as-is.
            Output ONLY the rewritten search query on a single line (at most 200 characters). No quotes or
            explanations.""";

    private Conversation() {}

    /** Presupuesto maximo de caracteres para el historial, reservando al menos dos tercios para codigo. */
    public static int historyBudget(int maxContextChars) {
        return Math.min(Math.max(0, maxContextChars / 3), MAX_HISTORY_CHARS);
    }

    /** Presupuesto restante para fragmentos de codigo una vez descontado el historial conservado. */
    public static int codeBudget(int maxContextChars, List<Message> trimmedHistory) {
        return Math.max(2000, maxContextChars - totalChars(trimmedHistory));
    }

    public static int totalChars(List<Message> messages) {
        if (messages == null || messages.isEmpty()) {
            return 0;
        }
        int total = 0;
        for (Message m : messages) {
            total += m.content().length();
        }
        return total;
    }

    /**
     * Conserva los turnos mas recientes ('user' y 'assistant' no vacios) dentro del limite de caracteres y turnos.
     * Si ni siquiera el turno mas reciente cabe entero, lo recorta al final para no perder del todo el hilo.
     */
    public static List<Message> trim(List<Message> history, int maxChars) {
        if (history == null || history.isEmpty() || maxChars <= 0) {
            return List.of();
        }
        var kept = new ArrayDeque<Message>();
        int used = 0;
        for (int i = history.size() - 1; i >= 0 && kept.size() < MAX_TURNS; i--) {
            Message m = history.get(i);
            if (m == null || m.content() == null || m.content().isBlank()) {
                continue;
            }
            if (!"user".equals(m.role()) && !"assistant".equals(m.role())) {
                continue;
            }
            String content = m.content().trim();
            if (used + content.length() > maxChars) {
                if (kept.isEmpty() && maxChars > 100) {
                    kept.addFirst(new Message(m.role(), content.substring(0, maxChars - 1) + "…"));
                }
                break;
            }
            kept.addFirst(new Message(m.role(), content));
            used += content.length();
        }
        return List.copyOf(kept);
    }

    /**
     * Convierte una pregunta de seguimiento en una consulta autonoma para el buscador (BM25 + embeddings). Si no hay
     * historial o el modelo falla, devuelve la pregunta original tal cual.
     */
    public static String contextualizeQuery(LlmClient llm, List<Message> history, String latestInput) {
        if (latestInput == null || latestInput.isBlank() || history == null || history.isEmpty()) {
            return latestInput == null ? "" : latestInput;
        }
        List<Message> recent = trim(history, REWRITE_HISTORY_CHARS);
        if (recent.isEmpty()) {
            return latestInput;
        }
        StringBuilder sb = new StringBuilder("Conversation history:\n");
        for (Message m : recent) {
            sb.append("user".equals(m.role()) ? "User: " : "Assistant: ").append(m.content()).append('\n');
        }
        sb.append("\nLatest user message:\n").append(latestInput);
        try {
            Progress.checkCancelled();
            Progress.report("Interpretando el contexto de la conversacion");
            String out = llm.chat(List.of(Message.system(REWRITE_SYSTEM), Message.user(sb.toString())));
            String cleaned = cleanQuery(out);
            return cleaned.isEmpty() ? latestInput : cleaned;
        } catch (LlmException e) {
            Progress.checkCancelled();
            return latestInput;
        }
    }

    /** Si el seguimiento es muy corto ("null?", "y eso?"), intenta deducir el idioma del ultimo turno del usuario. */
    public static String resolveLanguage(String latestInput, List<Message> history, String acceptLanguage) {
        String detected = Language.detect(latestInput, 1);
        if (detected != null) {
            return detected;
        }
        if (history != null) {
            for (int i = history.size() - 1; i >= 0; i--) {
                Message m = history.get(i);
                if (m != null && "user".equals(m.role())) {
                    String prev = Language.detect(m.content(), 1);
                    if (prev != null) {
                        return prev;
                    }
                }
            }
        }
        return Language.resolve(latestInput, acceptLanguage);
    }

    private static String cleanQuery(String raw) {
        if (raw == null) {
            return "";
        }
        String firstLine = raw.trim().split("\\R", 2)[0].trim();
        if (firstLine.length() >= 2 && ((firstLine.startsWith("\"") && firstLine.endsWith("\""))
                || (firstLine.startsWith("'") && firstLine.endsWith("'")))) {
            firstLine = firstLine.substring(1, firstLine.length() - 1).trim();
        }
        return firstLine.length() > MAX_REWRITTEN_CHARS ? firstLine.substring(0, MAX_REWRITTEN_CHARS) : firstLine;
    }
}
