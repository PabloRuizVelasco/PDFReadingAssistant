-- AI PDF Reader schema
create extension if not exists vector;
create extension if not exists pgcrypto;

create table if not exists public.documents (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  title text not null,
  storage_path text not null,
  page_count integer not null default 0,
  ingest_status text not null default 'pending',
  ingest_error text,
  created_at timestamptz not null default now()
);

create table if not exists public.highlights (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  document_id uuid not null references public.documents (id) on delete cascade,
  page integer not null,
  selected_text text not null,
  start_index integer,
  end_index integer,
  rects jsonb not null default '[]'::jsonb,
  color text not null default '#FDE047',
  created_at timestamptz not null default now()
);

create table if not exists public.document_chunks (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  document_id uuid not null references public.documents (id) on delete cascade,
  page integer not null,
  content text not null,
  embedding vector(1536)
);

create table if not exists public.conversations (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  document_id uuid not null references public.documents (id) on delete cascade,
  highlight_id uuid references public.highlights (id) on delete set null,
  created_at timestamptz not null default now()
);

create table if not exists public.messages (
  id uuid primary key default gen_random_uuid(),
  conversation_id uuid not null references public.conversations (id) on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade,
  role text not null check (role in ('user', 'assistant')),
  content text not null,
  created_at timestamptz not null default now()
);

create index if not exists documents_user_id_idx on public.documents (user_id, created_at desc);
create index if not exists highlights_document_id_idx on public.highlights (document_id);
create index if not exists document_chunks_document_id_idx on public.document_chunks (document_id);
create index if not exists conversations_document_id_idx on public.conversations (document_id);
create index if not exists messages_conversation_id_idx on public.messages (conversation_id, created_at);

alter table public.documents enable row level security;
alter table public.highlights enable row level security;
alter table public.document_chunks enable row level security;
alter table public.conversations enable row level security;
alter table public.messages enable row level security;

create policy "documents_owner" on public.documents
  for all using (auth.uid() = user_id) with check (auth.uid() = user_id);

create policy "highlights_owner" on public.highlights
  for all using (auth.uid() = user_id) with check (auth.uid() = user_id);

create policy "chunks_owner" on public.document_chunks
  for all using (auth.uid() = user_id) with check (auth.uid() = user_id);

create policy "conversations_owner" on public.conversations
  for all using (auth.uid() = user_id) with check (auth.uid() = user_id);

create policy "messages_owner" on public.messages
  for all using (auth.uid() = user_id) with check (auth.uid() = user_id);

create or replace function public.match_document_chunks (
  query_embedding vector(1536),
  match_document_id uuid,
  match_count integer default 8
)
returns table (
  id uuid,
  page integer,
  content text,
  similarity double precision
)
language sql
stable
security invoker
set search_path = public
as $$
  select
    document_chunks.id,
    document_chunks.page,
    document_chunks.content,
    1 - (document_chunks.embedding <=> query_embedding) as similarity
  from public.document_chunks
  where document_chunks.document_id = match_document_id
    and document_chunks.user_id = auth.uid()
    and document_chunks.embedding is not null
  order by document_chunks.embedding <=> query_embedding
  limit match_count;
$$;

grant execute on function public.match_document_chunks(vector, uuid, integer) to authenticated;

insert into storage.buckets (id, name, public)
values ('library', 'library', false)
on conflict (id) do nothing;

create policy "library_select"
on storage.objects for select
using (bucket_id = 'library' and (storage.foldername(name))[1] = auth.uid()::text);

create policy "library_insert"
on storage.objects for insert
with check (bucket_id = 'library' and (storage.foldername(name))[1] = auth.uid()::text);

create policy "library_update"
on storage.objects for update
using (bucket_id = 'library' and (storage.foldername(name))[1] = auth.uid()::text);

create policy "library_delete"
on storage.objects for delete
using (bucket_id = 'library' and (storage.foldername(name))[1] = auth.uid()::text);
