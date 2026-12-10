package com.localis;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.localis.TestSupport.FakeLlm;
import com.localis.llm.LlmClient.Message;
import com.localis.llm.LlmException;
import com.localis.rag.Conversation;
import java.util.List;
import org.junit.jupiter.api.Test;

class ConversationTest {

    @Test
    void trimKeepsMostRecentValidTurnsWithinBudget() {
        List<Message> history = List.of(
                Message.user("primera pregunta muy antigua"),
                Message.assistant("primera respuesta muy antigua"),
                Message.system("ignorado"),
                Message.user("   "),
                Message.user("segunda pregunta"),
                Message.assistant("segunda respuesta"));

        List<Message> trimmed = Conversation.trim(history, 40);
        assertEquals(2, trimmed.size());
        assertEquals("segunda pregunta", trimmed.get(0).content());
        assertEquals("segunda respuesta", trimmed.get(1).content());
    }

    @Test
    void trimTruncatesSingleOversizedTurnInsteadOfDroppingAllContext() {
        String longAnswer = "a".repeat(500);
        List<Message> trimmed = Conversation.trim(List.of(Message.assistant(longAnswer)), 200);
        assertEquals(1, trimmed.size());
        assertEquals(200, trimmed.get(0).content().length());
        assertTrue(trimmed.get(0).content().endsWith("…"));
    }

    @Test
    void contextualizeQuerySkipsLlmWithoutHistoryAndRewritesWithHistory() {
        FakeLlm llm = new FakeLlm();
        assertEquals("hola", Conversation.contextualizeQuery(llm, List.of(), "hola"));
        assertTrue(llm.chatCalls.isEmpty());

        llm.chatHandler = msgs -> "\"InvoiceCalculator calculateInvoiceTotal zero items\"\nextra line";
        String rewritten = Conversation.contextualizeQuery(llm, List.of(
                Message.user("¿Qué hace InvoiceCalculator?"),
                Message.assistant("Calcula totales en calculateInvoiceTotal.")), "¿y si items es 0?");

        assertEquals("InvoiceCalculator calculateInvoiceTotal zero items", rewritten);
        assertEquals(1, llm.chatCalls.size());
        assertTrue(llm.chatCalls.get(0).get(1).content().contains("InvoiceCalculator"));
    }

    @Test
    void contextualizeQueryFallsBackToOriginalOnLlmFailure() {
        FakeLlm llm = new FakeLlm();
        llm.chatHandler = msgs -> {
            throw new LlmException("offline");
        };
        String out = Conversation.contextualizeQuery(llm, List.of(Message.user("prev")), "¿y eso?");
        assertEquals("¿y eso?", out);
    }

    @Test
    void resolveLanguageFallsBackToPreviousUserTurnForShortFollowUps() {
        List<Message> englishHistory = List.of(
                Message.user("How does the invoice calculator work?"),
                Message.assistant("It computes subtotal and tax."));
        assertEquals("English", Conversation.resolveLanguage("null?", englishHistory, "es-ES"));
        assertEquals("Spanish", Conversation.resolveLanguage("¿y qué devuelve si es nulo?", englishHistory, "en-US"));
    }
}
