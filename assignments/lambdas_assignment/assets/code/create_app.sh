sudo tee /var/www/html/app.js > /dev/null << 'EOF'
// ============================================================================
// CONFIGURACIÓN: Pega aquí las 5 Function URLs de tus Lambdas (Opción B)
// ============================================================================
const API = {
  LOGIN: "https://fvnh4fh3agsq2a5h4fcqb4r4k40bdusf.lambda-url.us-east-1.on.aws/".replace(/\/+$/, ""),
  VALIDATE: "https://baqko4ywggz6ccfzlfpgwctmwy0raddx.lambda-url.us-east-1.on.aws/".replace(/\/+$/, ""),
  UPLOAD: "https://rjksr7byiwlx7wd34dyay3m5ym0kmpzj.lambda-url.us-east-1.on.aws/".replace(/\/+$/, ""),
  CREATE: "https://iafxdpipxxuauh3jxw3tsjshjy0yyxir.lambda-url.us-east-1.on.aws/".replace(/\/+$/, ""),
  GET: "https://nsbbg5xkm5l3mngma2y2mv65qq0wjtqp.lambda-url.us-east-1.on.aws/".replace(/\/+$/, "")
};

const MAX_IMG = 10 * 1024 * 1024; // 10 MiB
const MAX_VID = 50 * 1024 * 1024; // 50 MiB
const ALLOWED_TYPES = ["image/jpeg", "image/png", "image/webp", "video/mp4"];

// Estado de sesión en memoria y sessionStorage
let authToken = sessionStorage.getItem("p3_token") || "";
let currentUsername = sessionStorage.getItem("p3_user") || "";

// Elementos del DOM
const loginView = document.getElementById("login-view");
const appView = document.getElementById("app-view");
const userBar = document.getElementById("user-bar");
const currentUserSpan = document.getElementById("current-user");
const loginForm = document.getElementById("login-form");
const loginMsg = document.getElementById("login-msg");
const postForm = document.getElementById("post-form");
const postText = document.getElementById("post-text");
const charCount = document.getElementById("char-count");
const postFile = document.getElementById("post-file");
const postMsg = document.getElementById("post-msg");
const feedDiv = document.getElementById("feed");

function showMsg(el, text, isError = false) {
  el.textContent = text;
  el.className = "msg " + (isError ? "error" : "success");
  el.classList.remove("hidden");
}

function hideMsg(el) {
  el.classList.add("hidden");
}

function setLoggedIn(token, username) {
  authToken = token;
  currentUsername = username;
  sessionStorage.setItem("p3_token", token);
  sessionStorage.setItem("p3_user", username);

  currentUserSpan.textContent = `Usuario: ${username}`;
  userBar.classList.remove("hidden");
  loginView.classList.add("hidden");
  appView.classList.remove("hidden");
  hideMsg(loginMsg);
  loadPosts();
}

function logout() {
  authToken = "";
  currentUsername = "";
  sessionStorage.removeItem("p3_token");
  sessionStorage.removeItem("p3_user");

  userBar.classList.add("hidden");
  appView.classList.add("hidden");
  loginView.classList.remove("hidden");
  feedDiv.innerHTML = "";
  postForm.reset();
  charCount.textContent = "0";
  hideMsg(postMsg);
}

// Al cargar la página, validar si había una sesión activa
window.addEventListener("DOMContentLoaded", async () => {
  if (!authToken) return;
  try {
    const res = await fetch(API.VALIDATE, {
      headers: { "Authorization": `Bearer ${authToken}` }
    });
    if (res.ok) {
      const data = await res.json();
      setLoggedIn(authToken, data.username || currentUsername);
    } else {
      logout();
    }
  } catch {
    logout();
  }
});

// Contador de caracteres
postText.addEventListener("input", () => {
  charCount.textContent = postText.value.length;
});

// 1. Login (p3-social-login)
loginForm.addEventListener("submit", async (e) => {
  e.preventDefault();
  hideMsg(loginMsg);
  const btn = document.getElementById("btn-login");
  btn.disabled = true;

  const username = document.getElementById("username").value.trim();
  const password = document.getElementById("password").value;

  try {
    const res = await fetch(API.LOGIN, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ username, password })
    });
    const data = await res.json();

    if (!res.ok) {
      showMsg(loginMsg, data.error || `Error ${res.status}`, true);
    } else {
      loginForm.reset();
      setLoggedIn(data.token, data.username);
    }
  } catch (err) {
    showMsg(loginMsg, "Error de red al conectar con Lambda (revisa CORS/URL).", true);
  } finally {
    btn.disabled = false;
  }
});

// Botón cerrar sesión
document.getElementById("btn-logout").addEventListener("click", () => {
  logout();
  showMsg(loginMsg, "Sesión cerrada correctamente.", false);
});

// Botón actualizar muro
document.getElementById("btn-refresh").addEventListener("click", loadPosts);

// 2. Publicar (URL prefirmada -> PUT directo a S3 -> Crear post en RDS)
postForm.addEventListener("submit", async (e) => {
  e.preventDefault();
  hideMsg(postMsg);

  const texto = postText.value.trim();
  const file = postFile.files[0];

  if (!texto && !file) {
    showMsg(postMsg, "Escribe un mensaje o selecciona un archivo.", true);
    return;
  }

  if (file) {
    if (!ALLOWED_TYPES.includes(file.type)) {
      showMsg(postMsg, "Formato no permitido. Usa JPEG, PNG, WebP o MP4.", true);
      return;
    }
    const maxAllowed = file.type === "video/mp4" ? MAX_VID : MAX_IMG;
    if (file.size > maxAllowed) {
      showMsg(postMsg, "El archivo supera el tamaño máximo permitido (10 MiB imagen / 50 MiB vídeo).", true);
      return;
    }
  }

  const btn = document.getElementById("btn-publish");
  btn.disabled = true;

  try {
    let s3Key = null;

    // Paso A y B: si hay archivo, pedir URL prefirmada PUT y subir directo a S3
    if (file) {
      showMsg(postMsg, "Solicitando permiso temporal de subida...", false);
      const resSign = await fetch(API.UPLOAD, {
        method: "POST",
        headers: {
          "Authorization": `Bearer ${authToken}`,
          "Content-Type": "application/json"
        },
        body: JSON.stringify({ content_type: file.type, size: file.size })
      });

      if (resSign.status === 401) { logout(); return; }
      const signData = await resSign.json();
      if (!resSign.ok) {
        throw new Error(signData.error || "No se pudo autorizar la subida.");
      }

      showMsg(postMsg, "Subiendo archivo directamente a S3...", false);
      const resS3 = await fetch(signData.upload_url, {
        method: "PUT",
        headers: { "Content-Type": file.type },
        body: file
      });

      if (!resS3.ok) {
        throw new Error(`Error al subir el archivo a S3 (HTTP ${resS3.status}). Revisa CORS del bucket.`);
      }
      s3Key = signData.s3_key;
    }

    // Paso C: registrar publicación en RDS
    showMsg(postMsg, "Guardando publicación...", false);
    const resCreate = await fetch(API.CREATE, {
      method: "POST",
      headers: {
        "Authorization": `Bearer ${authToken}`,
        "Content-Type": "application/json"
      },
      body: JSON.stringify({ texto, s3_key: s3Key })
    });

    if (resCreate.status === 401) { logout(); return; }
    const createData = await resCreate.json();
    if (!resCreate.ok) {
      throw new Error(createData.error || "No se pudo crear la publicación.");
    }

    postForm.reset();
    charCount.textContent = "0";
    showMsg(postMsg, "Publicación creada correctamente.", false);
    await loadPosts();
  } catch (err) {
    showMsg(postMsg, err.message, true);
  } finally {
    btn.disabled = false;
  }
});

// 3. Cargar publicaciones propias (p3-social-get-posts)
async function loadPosts() {
  feedDiv.innerHTML = "<p>Cargando publicaciones...</p>";
  try {
    const res = await fetch(API.GET, {
      headers: { "Authorization": `Bearer ${authToken}` }
    });

    if (res.status === 401) {
      logout();
      showMsg(loginMsg, "Tu sesión ha caducado. Inicia sesión de nuevo.", true);
      return;
    }

    const data = await res.json();
    if (!res.ok) {
      feedDiv.innerHTML = `<div class="msg error">${data.error || "Error cargando el muro"}</div>`;
      return;
    }

    const posts = data.publicaciones || [];
    if (posts.length === 0) {
      feedDiv.innerHTML = `<div class="card"><p>Aún no tienes publicaciones. ¡Crea la primera arriba!</p></div>`;
      return;
    }

    feedDiv.innerHTML = "";
    posts.forEach((p) => {
      const card = document.createElement("article");
      card.className = "post-card";

      const meta = document.createElement("div");
      meta.className = "post-meta";
      meta.innerHTML = `<strong>@${escapeHtml(currentUsername)}</strong><span>${escapeHtml(p.fecha || "")}</span>`;
      card.appendChild(meta);

      if (p.texto) {
        const textEl = document.createElement("p");
        textEl.className = "post-text";
        textEl.textContent = p.texto;
        card.appendChild(textEl);
      }

      if (p.media_url) {
        if (p.tipo_media === "video") {
          const video = document.createElement("video");
          video.className = "post-media";
          video.controls = true;
          video.src = p.media_url;
          card.appendChild(video);
        } else {
          const img = document.createElement("img");
          img.className = "post-media";
          img.alt = "Imagen adjunta";
          img.src = p.media_url;
          card.appendChild(img);
        }
      }

      feedDiv.appendChild(card);
    });
  } catch (err) {
    feedDiv.innerHTML = `<div class="msg error">Error de conexión al cargar publicaciones.</div>`;
  }
}

function escapeHtml(str) {
  return String(str)
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;");
}
EOF
