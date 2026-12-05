# Lumi Foco: como vender a assinatura pela Greenn

## Conta de teste (modo demonstração)
Na tela de login, toque em **"👀 Entrar com a conta de teste"**. Ela já vem com 14 dias de dados de exemplo, então dá para ver o relatório dos pais funcionando.

| | |
|---|---|
| E-mail | `demo@lumifoco.test` |
| Senha | `lumi1234` |
| PIN da Área dos pais | `1234` |

Esta conta existe só no modo demonstração. Quando você ligar o modo de venda (nuvem), o botão da conta de teste desaparece.

## Como a venda funciona
```
Pais criam a conta no app  ──►  tocam em "Assinar"  ──►  pagam no checkout da Greenn
                                                              │
                                    Greenn avisa o seu servidor (webhook)
                                                              ▼
        App libera o Premium  ◄──  Supabase grava "assinatura ativa" para aquele e-mail
```
- **Greenn**: vende, cobra todo mês ou ano e avisa quando a assinatura é paga, fica pendente ou é cancelada.
- **Supabase** (tem plano gratuito): guarda as contas (login de verdade, com "esqueci a senha") e o progresso da criança na nuvem. Assim os pais veem o relatório em qualquer aparelho.
- **Regra importante**: os pais precisam comprar na Greenn **com o mesmo e-mail** da conta do app.

## Passo a passo

### 1. Criar o produto na Greenn
1. Crie um produto do tipo **assinatura** e duas ofertas: **Mensal** e **Anual**. Os preços no app (R$ 19,90 por mês e R$ 47 por ano) precisam ser iguais aos das ofertas na Greenn.
2. Copie o **link de checkout** de cada oferta.
3. Na página de obrigado do produto, coloque o endereço do app com `#obrigado` no final. Exemplo: `https://seu-app.netlify.app/#obrigado`.

### 2. Criar o projeto no Supabase
1. Crie uma conta e um projeto em supabase.com.
2. Vá em **SQL Editor**, cole o arquivo `supabase/schema.sql` e clique em **Run**.
3. Em **Authentication > Sign In / Providers**, a opção **"Confirm email" está DESLIGADA** (decisão de 04/12/2026). O e-mail padrão do Supabase no plano grátis só envia para a equipe do projeto e no máximo 2 por hora, então os clientes não receberiam o link de confirmação.
   - Risco: alguém poderia criar uma conta com o e-mail de um cliente que pagou mas ainda não criou a conta. Por isso, oriente sempre: **crie a conta no app primeiro, depois assine**.
   - "Esqueci minha senha" também depende de e-mail e não chega aos clientes. Para ligar a confirmação de novo e fazer a recuperação de senha funcionar, configure um SMTP próprio (por exemplo, Brevo, grátis até 300 e-mails por dia) em **Authentication > Emails > SMTP Settings**.
4. Em **Authentication > URL Configuration**, coloque o endereço do app (passo 4) em **Site URL** e em **Redirect URLs**.
5. Em **Project Settings > API**, copie a **Project URL** e a chave **anon public**.

### 3. Publicar a função que recebe a Greenn
1. Instale o Supabase CLI e rode, dentro da pasta `lumi-foco`:
   ```
   supabase login
   supabase link --project-ref SEU_PROJECT_REF
   supabase secrets set GREENN_WEBHOOK_TOKEN=um-token-longo-e-aleatorio
   supabase functions deploy greenn-webhook --no-verify-jwt
   ```
   O `--no-verify-jwt` é necessário porque a Greenn não envia login do Supabase. A proteção é o token.
2. Opcional: `supabase secrets set GREENN_PRODUCT_IDS=123456` para aceitar só o seu produto.
3. Na Greenn: **Produtos > Meus Produtos > ⚙️ > Entrega e integrações > + Adicionar entrega > Webhook > Adicionar**.
   - Ligue os eventos de **Assinatura**: paga, em trial, aguardando pagamento, não paga, cancelada e finalizada.
   - Em **Enviar para a URL**, coloque:
     `https://cycewpzileanvxbiipyj.supabase.co/functions/v1/dynamic-service?token=SEU_TOKEN (veja LUMI-FOCO-SEGREDOS.txt em Downloads)`
   - Clique em **Criar Liberação** e use o **webhook de teste** do painel para conferir.

### 4. Configurar e hospedar o app
1. No `index.html`, procure `CONFIG` e preencha:
   - `backend.supabaseUrl` e `backend.supabaseAnonKey` (do passo 2);
   - `checkout` de cada plano (links do passo 1).
2. O app já está hospedado no **GitHub Pages**: https://thiagolima1709-afk.github.io/lumi-foco/
   Toda alteração enviada ao repositório (`git push`) atualiza o site em cerca de 1 minuto. Esse é o endereço que vai na página de obrigado da Greenn (com `#obrigado`) e no Supabase (Site URL).
3. Teste: crie uma conta, assine com um cupom de 100% ou com o menor valor possível, toque em **"Já assinei, atualizar"** e veja o plano virar Premium.

## Aba Admin (só para você)
Na **Área dos pais**, a sua conta tem uma aba a mais: **🛠️ Admin**. Nela você:
- vê todas as contas criadas, quem pagou, quem está no teste grátis e quem comprou mas ainda não criou a conta;
- **dá acesso Premium** a qualquer e-mail, com prazo (7 dias, 30 dias, 3 meses, 1 ano ou sem prazo), mesmo antes de a pessoa criar a conta;
- **altera** (libera ou bloqueia) e **exclui** acessos;
- **troca a senha** de um cliente que esqueceu (depois envie a nova senha para ele);
- **troca o e-mail** de um cliente (a senha continua a mesma e o acesso vai junto; renovações da Greenn seguem chegando no e-mail da compra);
- **apaga a conta** de um cliente (some o login e o progresso; não tem volta).

Segurança: quem é admin fica na tabela `admins` do Supabase (pelo id da conta). O banco confere isso em toda leitura e alteração, então ninguém mais consegue usar essas funções, mesmo mexendo no app. O SQL está em `supabase/admin.sql`. Para adicionar outro admin, rode no SQL Editor a última linha desse arquivo com o e-mail da pessoa (a conta precisa existir).

Se a Greenn mandar um aviso depois de você alterar um acesso à mão, o aviso da Greenn vale (ex.: você bloqueou, mas o cliente pagou de novo: o acesso volta).

## O que cada status da Greenn faz
| Status da assinatura | Acesso Premium |
|---|---|
| paga (`paid`), em trial (`trialing`) | ✅ liberado |
| aguardando pagamento (`pending_payment`, ainda dentro da tolerância de 20 dias) | ✅ mantido |
| não paga (`unpaid`), cancelada (`canceled`), reembolso, chargeback | ❌ bloqueado |

Conta nova no app também ganha 7 dias de Premium grátis (`CONFIG.trialDays`). Para não dar teste pelo app, coloque `0`.

## Pontos para conferir com a Greenn
- A Greenn **não assina** os webhooks. Por isso o token vai na URL. Guarde esse token em segredo.
- Não encontrei na documentação pública o nome exato do status "Assinatura Finalizada", nem a política de reenvio. Confirme com o suporte da Greenn e, se for preciso, ajuste as listas `ATIVOS` e `INATIVOS` no arquivo `supabase/functions/greenn-webhook/index.ts`.
- Documentação técnica da Greenn: greenn.com.br/ajuda/vendo/webhook/ e apiadm.greenn.com.br/docs/api

## Cuidados legais (app para crianças)
- **LGPD**: dados de crianças exigem consentimento de um dos pais ou responsável e devem ser os mínimos possíveis (art. 14). O servidor guarda só o e-mail e a situação da assinatura, sem CPF nem telefone.
- Tenha **Termos de Uso** e **Política de Privacidade** reais antes de vender.
- Não prometa tratamento ou "cura": o app é um **apoio** e não substitui profissionais de saúde.
