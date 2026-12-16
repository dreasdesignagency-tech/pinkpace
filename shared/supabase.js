// Conexão com o Supabase usada pelo app das alunas (/app) e pelo dashboard (/admin).
// Mesmo projeto do Picnic. A chave abaixo é a pública (publishable): pode ficar no site.
// Abra qualquer página com ?demo no fim do endereço pra ver com dados de exemplo.
(function () {
  var URL_ = 'https://ovlwxtmyfkylkpbajlln.supabase.co';
  var KEY = 'sb_publishable_1y0ikHnF_QMuyDxKDmMfmQ_layrCNa9';
  var STORE = 'pinkpace-sessao';

  var sess = null;
  try { sess = JSON.parse(localStorage.getItem(STORE) || 'null'); } catch (e) {}
  function guardar(s) { sess = s; try { s ? localStorage.setItem(STORE, JSON.stringify(s)) : localStorage.removeItem(STORE); } catch (e) {} }
  function erro(msg, code) { var e = new Error(msg); e.code = code; return e; }

  async function auth(path, body, bearer) {
    var h = { apikey: KEY, 'Content-Type': 'application/json' };
    if (bearer) h.Authorization = 'Bearer ' + bearer;
    var r = await fetch(URL_ + '/auth/v1/' + path, { method: 'POST', headers: h, body: JSON.stringify(body || {}) });
    var j = await r.json().catch(function () { return {}; });
    if (!r.ok) throw erro(j.error_description || j.msg || j.message || 'erro', j.error_code || j.error || r.status);
    return j;
  }
  function sessao(j) {
    return { access_token: j.access_token, refresh_token: j.refresh_token, expira: Date.now() + (j.expires_in || 3600) * 1000, id: j.user && j.user.id, email: j.user && j.user.email };
  }
  async function token() {
    if (!sess) throw erro('sem sessão', 'sem_sessao');
    if (Date.now() > sess.expira - 60000) {
      try { guardar(sessao(await auth('token?grant_type=refresh_token', { refresh_token: sess.refresh_token }))); }
      catch (e) { guardar(null); throw erro('sessão expirada', 'sem_sessao'); }
    }
    return sess.access_token;
  }

  window.PP = {
    demo: /[?&]demo\b/.test(location.search),
    get sessao() { return sess; },

    entrar: async function (email, senha) { guardar(sessao(await auth('token?grant_type=password', { email: email, password: senha }))); return sess; },

    // Cria a conta. Se o projeto pede confirmação por e-mail, volta sem sessão.
    criarConta: async function (email, senha, dados) {
      var j = await auth('signup', { email: email, password: senha, data: dados || {} });
      if (j.access_token) { guardar(sessao(j)); return sess; }
      return null;
    },

    recuperarSenha: function (email) { return auth('recover', { email: email }); },

    sair: async function () {
      try { if (sess) await auth('logout', {}, sess.access_token); } catch (e) {}
      guardar(null);
    },

    // Chamada à API REST. path começa com /rest/v1/...
    api: async function (method, path, body, extra) {
      var t = await token();
      var h = Object.assign({ apikey: KEY, Authorization: 'Bearer ' + t, 'Content-Type': 'application/json' }, extra || {});
      var r = await fetch(URL_ + path, { method: method, headers: h, body: body === undefined ? undefined : JSON.stringify(body) });
      if (r.status === 401) { guardar(null); throw erro('sessão expirada', 'sem_sessao'); }
      var txt = await r.text();
      if (!r.ok) {
        var j = {}; try { j = JSON.parse(txt); } catch (e) {}
        // Tabela que ainda não existe: o SQL do app não foi rodado no Supabase.
        if (j.code === 'PGRST205' || j.code === '42P01' || j.code === 'PGRST202') throw erro('banco sem as tabelas do app', 'sem_banco');
        throw erro(j.message || txt || 'erro', j.code || r.status);
      }
      return txt ? JSON.parse(txt) : null;
    },

    rpc: function (nome, args) { return PP.api('POST', '/rest/v1/rpc/' + nome, args || {}); }
  };
})();
