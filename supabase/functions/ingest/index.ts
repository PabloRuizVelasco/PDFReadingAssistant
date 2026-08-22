const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
};

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: cors });
  }

  try {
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
    const chunks = body.chunks as Array<{ page: number; content: string }>;
    const replace = Boolean(body.replace);
    if (!documentId || !Array.isArray(chunks) || chunks.length === 0) {
      return json({ error: "document_id and chunks are required" }, 400);
    }

    const { data: document, error: docError } = await supabase
      .from("documents")
      .select("id")
      .eq("id", documentId)
      .single();
    if (docError || !document) {
      return json({ error: "Document not found" }, 404);
    }

    if (replace) {
      await supabase.from("document_chunks").delete().eq("document_id", documentId);
    }

    const inputs = chunks.map((chunk) => chunk.content.slice(0, 8000));
    const embeddingResponse = await fetch("https://api.openai.com/v1/embeddings", {
      method: "POST",
      headers: {
        Authorization: `Bearer ${openaiKey}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({
        model: "text-embedding-3-small",
        input: inputs,
      }),
    });
    if (!embeddingResponse.ok) {
      const text = await embeddingResponse.text();
      return json({ error: `Embedding failed: ${text}` }, 500);
    }
    const embeddingJson = await embeddingResponse.json();
    const rows = chunks.map((chunk, index) => ({
      user_id: userData.user.id,
      document_id: documentId,
      page: chunk.page,
      content: chunk.content,
      embedding: embeddingJson.data[index].embedding,
    }));

    const { error: insertError } = await supabase.from("document_chunks").insert(rows);
    if (insertError) {
      return json({ error: insertError.message }, 500);
    }

    return json({ ok: true, inserted: rows.length });
  } catch (error) {
    return json({ error: String(error) }, 500);
  }
});

function json(payload: unknown, status = 200) {
  return new Response(JSON.stringify(payload), {
    status,
    headers: { ...cors, "Content-Type": "application/json" },
  });
}
