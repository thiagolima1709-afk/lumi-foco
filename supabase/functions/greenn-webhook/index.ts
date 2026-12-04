// Lumi Foco: recebe os avisos (webhooks) da Greenn e libera/bloqueia o Premium.
//
// A Greenn envia um POST em JSON a cada mudança de status. Campos usados:
//   type          "contract" (assinatura) | "sale" (venda) | "lead" (checkout abandonado)
//   currentStatus  assinatura: paid, trialing, pending_payment, unpaid, canceled
//                  venda:      paid, refused, refunded, chargedback, waiting_payment
//   client.email, product.id, contract.id, contract.current_period_end
//
// A Greenn não assina os avisos. Por isso a URL cadastrada no painel leva um
// token secreto: .../greenn-webhook?token=SEU_TOKEN
//
// Variáveis (Supabase > Edge Functions > Secrets):
//   GREENN_WEBHOOK_TOKEN  token secreto que você inventa (longo e aleatório)
//   GREENN_PRODUCT_IDS    opcional: ids dos produtos aceitos, separados por vírgula
// SUPABASE_URL e SUPABASE_SERVICE_ROLE_KEY já existem nas funções do Supabase.
//
// Publicar:  supabase functions deploy greenn-webhook --no-verify-jwt

import { createClient } from "npm:@supabase/supabase-js@2";

// Dá acesso: pago, em teste e aguardando pagamento (a Greenn ainda está na tolerância).
const ATIVOS = new Set(["paid", "trialing", "pending_payment"]);
// Tira o acesso: não pago depois da tolerância, cancelado, reembolsado, chargeback.
const INATIVOS = new Set(["unpaid", "canceled", "cancelled", "refunded", "chargedback", "ended"]);

const resposta = (msg: string, status = 200) => new Response(msg, { status });

// Chave de serviço: projetos antigos usam SUPABASE_SERVICE_ROLE_KEY; os novos, SUPABASE_SECRET_KEYS.
function chaveServico(): string {
  const legado = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (legado) return legado;
  try {
    const k = JSON.parse(Deno.env.get("SUPABASE_SECRET_KEYS") ?? "{}");
    return k.default ?? Object.values(k)[0] ?? "";
  } catch { return ""; }
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return resposta("Use POST", 405);

  const token = Deno.env.get("GREENN_WEBHOOK_TOKEN") ?? "";
  if (!token || new URL(req.url).searchParams.get("token") !== token) {
    return resposta("Não autorizado", 401);
  }

  let ev: any;
  try { ev = await req.json(); } catch { return resposta("JSON inválido", 400); }

  if (ev?.type === "lead") return resposta("Checkout abandonado: ignorado");

  const email = String(ev?.client?.email ?? "").trim().toLowerCase();
  const status = String(ev?.currentStatus || ev?.contract?.status || ev?.sale?.status || "").toLowerCase();
  const produtoId = String(ev?.product?.id ?? "");
  // Respondemos 200 nos casos ignorados para a Greenn não reenviar sem fim.
  if (!email || !status) return resposta("Sem e-mail ou status: ignorado");

  const aceitos = (Deno.env.get("GREENN_PRODUCT_IDS") ?? "").split(",").map((s) => s.trim()).filter(Boolean);
  if (aceitos.length && !aceitos.includes(produtoId)) return resposta("Outro produto: ignorado");

  // Status que não mudam o acesso (ex.: venda recusada ou aguardando boleto/Pix).
  if (!ATIVOS.has(status) && !INATIVOS.has(status)) return resposta(`Status ${status}: ignorado`);

  const sb = createClient(Deno.env.get("SUPABASE_URL")!, chaveServico(), { auth: { persistSession: false } });
  const { error } = await sb.from("assinaturas").upsert({
    email,
    ativo: ATIVOS.has(status),
    status,
    produto_id: produtoId || null,
    contrato_id: ev?.contract?.id != null ? String(ev.contract.id) : null,
    fim_periodo: ev?.contract?.current_period_end ? String(ev.contract.current_period_end) : null,
    atualizado_em: new Date().toISOString(),
  }, { onConflict: "email" });

  if (error) {
    console.error("Erro ao salvar assinatura", error.message);
    return resposta("Erro ao salvar", 500); // a Greenn pode tentar de novo
  }
  return resposta("ok");
});
