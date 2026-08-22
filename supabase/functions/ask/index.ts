const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
};

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: cors });
  }

  const openaiKey = Deno.env.get("OPENAI_API_KEY");
  if (!openaiKey) {
    return json({ error: "OPENAI_API_KEY is not set" }, 500);
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
  const supabaseAnon = Deno.env.get("SUPABASE_ANON_KEY")!;
  const authHeader = req.headers.get("Authorization");
  if (!authHeader) {
    return json({ error: "Missing Authorization" }, 401);
  }

  const { createClient } = await import(
    "https://esm.sh/@supabase/supabase-js@2.49.1"
  );
  const supabase = createClient(supabaseUrl, supabaseAnon, {
    global: { headers: { Authorization: authHeader } },
  });
  const { data: userData, error: userError } = await supabase.auth.getUser();
  if (userError || !userData.user) {
    return json({ error: "Unauthorized" }, 401);
  }

  const body = await req.json();
  const documentId = body.document_id as string;
  const conversationId = body.conversation_id as string | undefined;
  const highlightText = String(body.highlight_text ?? "").trim();
  const page = Number(body.page ?? 1);
  const mode = String(body.mode ?? "ask");
  const question = String(body.question ?? "").trim();

  if (!documentId || !highlightText) {
    return json({ error: "document_id and highlight_text are required" }, 400);
  }

  const userPrompt = buildUserPrompt(mode, highlightText, page, question);
  const query = `${highlightText}\n${question}`.slice(0, 8000);

  const embeddingResponse = await fetch("https://api.openai.com/v1/embeddings", {
    method: "POST",
    headers: {
      Authorization: `Bearer ${openaiKey}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify({
      model: "text-embedding-3-small",
      input: query,
    }),
  });
  if (!embeddingResponse.ok) {
    return json({ error: await embeddingResponse.text() }, 500);
  }
  const embeddingJson = await embeddingResponse.json();
  const embedding = embeddingJson.data[0].embedding;

  const { data: matches, error: matchError } = await supabase.rpc(
    "match_document_chunks",
    {
      query_embedding: embedding,
      match_document_id: documentId,
      match_count: 8,
    },
  );
  if (matchError) {
    return json({ error: matchError.message }, 500);
  }

  const { data: pageChunks } = await supabase
    .from("document_chunks")
    .select("page, content")
    .eq("document_id", documentId)
    .eq("page", page)
    .limit(5);

  const contextParts = [
    ...((matches ?? []) as Array<{ page: number; content: string }>).map(
      (row) => `[p.${row.page}] ${row.content}`,
    ),
    ...((pageChunks ?? []) as Array<{ page: number; content: string }>).map(
      (row) => `[p.${row.page}] ${row.content}`,
    ),
  ];
  const context = unique(contextParts).slice(0, 12).join("\n\n").slice(0, 12000);

  let conversation = conversationId;
  if (!conversation) {
    const { data: created, error: convError } = await supabase
      .from("conversations")
      .insert({
        user_id: userData.user.id,
        document_id: documentId,
        highlight_id: body.highlight_id ?? null,
      })
      .select("id")
      .single();
    if (convError || !created) {
      return json({ error: convError?.message ?? "Could not create conversation" }, 500);
    }
    conversation = created.id as string;
  }

  await supabase.from("messages").insert({
    conversation_id: conversation,
    user_id: userData.user.id,
    role: "user",
    content: userPrompt,
  });

  const openaiResponse = await fetch("https://api.openai.com/v1/chat/completions", {
    method: "POST",
    headers: {
      Authorization: `Bearer ${openaiKey}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify({
      model: "gpt-4o-mini",
      stream: true,
      temperature: 0.2,
      messages: [
        {
          role: "system",
          content:
            "You are a reading assistant inside a PDF library app. Answer using the provided document excerpts. If the excerpts are not enough, say so. Be concise. Quote short phrases when helpful.",
        },
        {
          role: "user",
          content: `Document excerpts:\n${context || "(no excerpts found)"}\n\n${userPrompt}`,
        },
      ],
    }),
  });

  if (!openaiResponse.ok || !openaiResponse.body) {
    return json({ error: await openaiResponse.text() }, 500);
  }

  const encoder = new TextEncoder();
  const decoder = new TextDecoder();
  let full = "";
  const stream = new ReadableStream({
    async start(controller) {
      const reader = openaiResponse.body!.getReader();
      let leftover = "";
      try {
        while (true) {
          const { done, value } = await reader.read();
          if (done) break;
          leftover += decoder.decode(value, { stream: true });
          const lines = leftover.split("\n");
          leftover = lines.pop() ?? "";
          for (const line of lines) {
            const trimmed = line.trim();
            if (!trimmed.startsWith("data:")) continue;
            const data = trimmed.slice(5).trim();
            if (data === "[DONE]") continue;
            try {
              const parsed = JSON.parse(data);
              const token = parsed.choices?.[0]?.delta?.content;
              if (typeof token === "string" && token.length > 0) {
                full += token;
                controller.enqueue(
                  encoder.encode(`data: ${JSON.stringify({ token })}\n\n`),
                );
              }
            } catch {
              // ignore malformed SSE chunks
            }
          }
        }
        await supabase.from("messages").insert({
          conversation_id: conversation,
          user_id: userData.user.id,
          role: "assistant",
          content: full || "(no response)",
        });
        controller.enqueue(encoder.encode("data: [DONE]\n\n"));
        controller.close();
      } catch (error) {
        controller.enqueue(
          encoder.encode(`data: ${JSON.stringify({ error: String(error) })}\n\n`),
        );
        controller.close();
      }
    },
  });

  return new Response(stream, {
    headers: {
      ...cors,
      "Content-Type": "text/event-stream",
      "Cache-Control": "no-cache",
    },
  });
});

function buildUserPrompt(
  mode: string,
  highlightText: string,
  page: number,
  question: string,
) {
  if (mode === "define") {
    return `Define this highlighted text from page ${page} in the context of the book:\n"${highlightText}"`;
  }
  if (mode === "meaning") {
    return `Explain the meaning of this passage from page ${page} in the context of the book:\n"${highlightText}"`;
  }
  return question
    ? `The reader highlighted this on page ${page}:\n"${highlightText}"\n\nQuestion: ${question}`
    : `The reader highlighted this on page ${page}:\n"${highlightText}"\n\nExplain it and answer anything important about it.`;
}

function unique(items: string[]) {
  return [...new Set(items)];
}

function json(payload: unknown, status = 200) {
  return new Response(JSON.stringify(payload), {
    status,
    headers: { ...cors, "Content-Type": "application/json" },
  });
}
