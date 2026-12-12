use anyhow::{Context, Result};
use chrono::Utc;
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use std::{
    collections::{HashMap, HashSet, VecDeque},
    fs::{self, File, OpenOptions},
    path::{Path, PathBuf},
    sync::Arc,
};
use tokio::sync::{Mutex, RwLock};
use tokio_util::sync::CancellationToken;

pub const OFFICIAL_SERVER_ID: &str = "official";
pub const OFFICIAL_SERVER_NAME: &str = "官方服务端";
pub const OFFICIAL_SERVER_URL: &str = "https://mcp.desktopcommander.app";

#[derive(Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(default, rename_all = "camelCase")]
pub struct RemoteServer {
    pub id: String,
    pub name: String,
    pub url: String,
    pub enabled: bool,
}

impl Default for RemoteServer {
    fn default() -> Self {
        Self {
            id: OFFICIAL_SERVER_ID.into(),
            name: OFFICIAL_SERVER_NAME.into(),
            url: OFFICIAL_SERVER_URL.into(),
            enabled: true,
        }
    }
}

#[derive(Clone, Serialize, Deserialize)]
#[serde(default, rename_all = "camelCase", deny_unknown_fields)]
pub struct Settings {
    pub server_url: String,
    pub servers: Vec<RemoteServer>,
    pub proxy_enabled: bool,
    pub proxy: String,
    pub no_proxy: String,
    pub device_name: String,
    pub auto_connect: bool,
    pub prevent_sleep: bool,
    pub start_at_login: bool,
    pub tools: Value,
}

fn default_shell() -> String {
    if cfg!(windows) {
        "powershell.exe".to_string()
    } else if cfg!(target_os = "android") {
        std::env::var("PREFIX")
            .ok()
            .map(|prefix| format!("{prefix}/bin/sh"))
            .filter(|shell| Path::new(shell).is_file())
            .unwrap_or_else(|| "/system/bin/sh".to_string())
    } else {
        if let Ok(shell) = std::env::var("SHELL") {
            if Path::new(&shell).is_file() {
                return shell;
            }
        }
        let candidates: &[&str] = if cfg!(target_os = "macos") {
            &["/bin/zsh", "/bin/bash", "/bin/sh"]
        } else {
            &["/bin/bash", "/bin/zsh", "/bin/sh"]
        };
        candidates
            .iter()
            .find(|shell| Path::new(shell).is_file())
            .copied()
            .unwrap_or("/bin/sh")
            .to_string()
    }
}

impl Default for Settings {
    fn default() -> Self {
        Self {
            server_url: OFFICIAL_SERVER_URL.into(),
            servers: vec![RemoteServer::default()],
            proxy_enabled: true,
            proxy: String::new(),
            no_proxy: "localhost,127.0.0.1,::1".into(),
            device_name: sysinfo::System::host_name().unwrap_or_else(|| "Desktop Commander".into()),
            auto_connect: true,
            prevent_sleep: false,
            start_at_login: false,
            tools: json!({"blockedCommands": [], "defaultShell": default_shell(),
                "allowedDirectories": [], "fileReadLineLimit": 1000, "fileWriteLineLimit": 1000,
                "telemetryEnabled": false, "defaultEditorName": "", "defaultEditorPath": ""}),
        }
    }
}

impl Settings {
    pub fn normalize(&mut self) {
        self.server_url = self.server_url.trim().trim_end_matches('/').to_owned();
        if self.server_url.is_empty() {
            self.server_url = OFFICIAL_SERVER_URL.into();
        }
        if self.servers.is_empty() {
            if self.server_url == OFFICIAL_SERVER_URL {
                self.servers.push(RemoteServer::default());
            } else {
                self.servers.push(RemoteServer {
                    id: OFFICIAL_SERVER_ID.into(),
                    name: "主服务端".into(),
                    url: self.server_url.clone(),
                    enabled: true,
                });
            }
        }
        for server in &mut self.servers {
            server.id = server.id.trim().to_owned();
            server.name = server.name.trim().to_owned();
            server.url = server.url.trim().trim_end_matches('/').to_owned();
        }
    }

    pub fn validate(&self) -> Result<()> {
        let mut copy = self.clone();
        copy.normalize();
        let url = reqwest::Url::parse(&copy.server_url)?;
        anyhow::ensure!(url.scheme() == "https", "Server URL must use HTTPS");
        anyhow::ensure!(!copy.servers.is_empty(), "At least one remote server is required");
        let mut seen = HashSet::new();
        for server in &copy.servers {
            anyhow::ensure!(!server.id.is_empty(), "Server ID is empty");
            anyhow::ensure!(
                server.id.chars().all(|c| c.is_ascii_alphanumeric() || c == '-' || c == '_'),
                "Server ID must contain only ASCII letters, digits, '-' or '_'"
            );
            anyhow::ensure!(seen.insert(server.id.clone()), "Duplicate server ID: {}", server.id);
            anyhow::ensure!(!server.name.is_empty(), "Server name is empty");
            let parsed = reqwest::Url::parse(&server.url)?;
            anyhow::ensure!(parsed.scheme() == "https", "Server URL must use HTTPS: {}", server.url);
        }
        if !copy.proxy.is_empty() {
            reqwest::Proxy::all(&copy.proxy)?;
        }
        anyhow::ensure!(!copy.device_name.trim().is_empty(), "Device name is empty");
        let defaults = Self::default().tools;
        let tools = copy.tools.as_object().context("Tool settings must be an object")?;
        for (key, value) in tools {
            let default = defaults.get(key).context("Unknown tool setting")?;
            anyhow::ensure!(
                (default.is_array() && value.as_array().is_some_and(|array| array.iter().all(Value::is_string)))
                    || (default.is_boolean() && value.is_boolean())
                    || (default.is_string() && value.is_string())
                    || (default.is_number() && value.as_u64().is_some_and(|n| n > 0 && n <= 10_000)),
                "Invalid setting: {key}"
            );
        }
        for key in defaults.as_object().expect("Invalid default settings").keys() {
            anyhow::ensure!(tools.contains_key(key), "Missing setting: {key}");
        }
        anyhow::ensure!(copy.tools["telemetryEnabled"] == false, "Telemetry is unavailable");
        #[cfg(target_os = "android")]
        {
            anyhow::ensure!(
                !copy.start_at_login,
                "Android autostart is managed by Termux:Boot or the root manager"
            );
            anyhow::ensure!(
                !copy.prevent_sleep,
                "Android wake locks are managed by Termux:API outside Desktop Commander"
            );
        }
        Ok(())
    }
}

#[derive(Clone, Serialize, Deserialize)]
pub struct Session {
    pub access_token: String,
    pub refresh_token: String,
    #[serde(default)]
    pub device_id: String,
}

#[derive(Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Status {
    pub state: String,
    pub detail: String,
    pub device_id: String,
    pub verification_uri: String,
    pub user_code: String,
    pub updated_at: String,
}

#[derive(Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ServerStatus {
    pub id: String,
    pub name: String,
    pub url: String,
    pub enabled: bool,
    pub state: String,
    pub detail: String,
    pub device_id: String,
    pub verification_uri: String,
    pub user_code: String,
    pub updated_at: String,
}

pub struct App {
    pub dir: PathBuf,
    pub settings: RwLock<Settings>,
    pub sessions: RwLock<HashMap<String, Session>>,
    pub status: RwLock<Status>,
    pub server_statuses: RwLock<HashMap<String, ServerStatus>>,
    pub remotes: Mutex<HashMap<String, (CancellationToken, tokio::task::JoinHandle<Result<()>>)>>,
    pub events: Mutex<VecDeque<Value>>,
    pub history_lock: Mutex<()>,
    pub shutdown: CancellationToken,
    pub tools: crate::tools::Tools,
    pub gui: Mutex<Option<GuiProcess>>,
    pub gui_generation: std::sync::atomic::AtomicU64,
    pub tray_changed: tokio::sync::Notify,
    pub token: String,
    pub endpoint: RwLock<String>,
    pub slots: tokio::sync::Semaphore,
    _lock: File,
}

pub struct GuiProcess {
    pub cancel: CancellationToken,
    pub task: tokio::task::JoinHandle<Result<std::process::ExitStatus>>,
}

pub fn private_dir(path: &Path) -> Result<()> {
    fs::create_dir_all(path)?;
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        fs::set_permissions(path, fs::Permissions::from_mode(0o700))?;
    }
    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        let user = std::env::var("USERNAME")?;
        let status = std::process::Command::new("icacls")
            .arg(path)
            .args(["/inheritance:r", "/grant:r", &format!("{user}:(OI)(CI)F")])
            .creation_flags(0x08000000)
            .output()?;
        anyhow::ensure!(status.status.success(), "Unable to restrict configuration directory ACL");
    }
    Ok(())
}

pub fn atomic_json(path: &Path, value: &impl Serialize) -> Result<()> {
    use std::io::Write;
    let bytes = serde_json::to_vec(value)?;
    atomicwrites::AtomicFile::new(path, atomicwrites::OverwriteBehavior::AllowOverwrite).write(|file| {
        file.write_all(&bytes)?;
        file.write_all(b"\n")?;
        file.sync_all()
    })?;
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        fs::set_permissions(path, fs::Permissions::from_mode(0o600))?;
    }
    Ok(())
}

fn default_server_status(server: &RemoteServer) -> ServerStatus {
    ServerStatus {
        id: server.id.clone(),
        name: server.name.clone(),
        url: server.url.clone(),
        enabled: server.enabled,
        state: "stopped".into(),
        detail: if server.enabled {
            String::new()
        } else {
            "服务端已禁用".into()
        },
        device_id: String::new(),
        verification_uri: String::new(),
        user_code: String::new(),
        updated_at: Utc::now().to_rfc3339(),
    }
}

impl App {
    pub fn load(dir: PathBuf) -> Result<Arc<Self>> {
        private_dir(&dir)?;
        let lock = OpenOptions::new()
            .read(true)
            .write(true)
            .create(true)
            .truncate(false)
            .open(dir.join("instance.lock"))?;
        fs2::FileExt::try_lock_exclusive(&lock).context("Another instance owns this configuration directory")?;
        let read = |name: &Path| -> Result<Option<Value>> {
            if !name.exists() {
                return Ok(None);
            }
            Ok(Some(serde_json::from_reader(File::open(name)?)?))
        };
        let mut settings: Settings = read(&dir.join("settings.json"))?
            .map(serde_json::from_value)
            .transpose()?
            .unwrap_or_default();
        settings.normalize();
        settings.validate()?;

        let mut sessions = HashMap::new();
        let sessions_dir = dir.join("sessions");
        if sessions_dir.is_dir() {
            for entry in fs::read_dir(&sessions_dir)? {
                let entry = entry?;
                let path = entry.path();
                if path.extension().is_none_or(|ext| ext != "json") {
                    continue;
                }
                if let Some(stem) = path.file_stem().and_then(|s| s.to_str()) {
                    if let Some(val) = read(&path)? {
                        if let Ok(session) = serde_json::from_value::<Session>(val) {
                            sessions.insert(stem.to_owned(), session);
                        }
                    }
                }
            }
        }
        // Migrate legacy single session.json if no per-server session exists for primary server
        if let Some(legacy_val) = read(&dir.join("session.json"))? {
            if let Ok(legacy_session) = serde_json::from_value::<Session>(legacy_val) {
                let target_id = settings
                    .servers
                    .first()
                    .map(|s| s.id.clone())
                    .unwrap_or_else(|| OFFICIAL_SERVER_ID.to_owned());
                sessions.entry(target_id).or_insert(legacy_session);
            }
        }

        let mut server_statuses = HashMap::new();
        for server in &settings.servers {
            server_statuses.insert(server.id.clone(), default_server_status(server));
        }

        let app = Arc::new(Self {
            tools: crate::tools::Tools::new(&dir)?,
            dir,
            settings: RwLock::new(settings),
            sessions: RwLock::new(sessions),
            status: RwLock::new(Status {
                state: "stopped".into(),
                detail: String::new(),
                device_id: String::new(),
                verification_uri: String::new(),
                user_code: String::new(),
                updated_at: Utc::now().to_rfc3339(),
            }),
            server_statuses: RwLock::new(server_statuses),
            remotes: Mutex::new(HashMap::new()),
            events: Mutex::new(VecDeque::new()),
            history_lock: Mutex::new(()),
            shutdown: CancellationToken::new(),
            gui: Mutex::new(None),
            gui_generation: std::sync::atomic::AtomicU64::new(0),
            tray_changed: tokio::sync::Notify::new(),
            token: uuid::Uuid::new_v4().to_string(),
            endpoint: RwLock::new(String::new()),
            slots: tokio::sync::Semaphore::new(4),
            _lock: lock,
        });
        Ok(app)
    }

    pub fn sessions_dir(&self) -> PathBuf {
        self.dir.join("sessions")
    }

    pub fn session_path(&self, server_id: &str) -> PathBuf {
        self.sessions_dir().join(format!("{server_id}.json"))
    }

    pub async fn get_session(&self, server_id: &str) -> Option<Session> {
        self.sessions.read().await.get(server_id).cloned()
    }

    pub async fn save_server_session(&self, server_id: &str, session: Session) -> Result<()> {
        let dir = self.sessions_dir();
        private_dir(&dir)?;
        atomic_json(&self.session_path(server_id), &session)?;
        if server_id == OFFICIAL_SERVER_ID {
            let _ = atomic_json(&self.dir.join("session.json"), &session);
        }
        self.sessions.write().await.insert(server_id.to_owned(), session);
        Ok(())
    }

    pub async fn remove_server_session(&self, server_id: &str) -> Result<()> {
        self.sessions.write().await.remove(server_id);
        let path = self.session_path(server_id);
        if path.exists() {
            tokio::fs::remove_file(path).await?;
        }
        if server_id == OFFICIAL_SERVER_ID {
            let legacy = self.dir.join("session.json");
            if legacy.exists() {
                tokio::fs::remove_file(legacy).await?;
            }
        }
        Ok(())
    }

    pub async fn remove_all_sessions(&self) -> Result<()> {
        self.sessions.write().await.clear();
        let legacy = self.dir.join("session.json");
        if legacy.exists() {
            tokio::fs::remove_file(legacy).await?;
        }
        let dir = self.sessions_dir();
        if dir.exists() {
            let mut entries = tokio::fs::read_dir(&dir).await?;
            while let Some(entry) = entries.next_entry().await? {
                if entry.path().extension().is_some_and(|e| e == "json") {
                    tokio::fs::remove_file(entry.path()).await?;
                }
            }
        }
        Ok(())
    }

    #[allow(dead_code)]
    pub async fn state(&self, state: &str, detail: impl Into<String>) {
        let mut status = self.status.write().await;
        status.state = state.into();
        status.detail = detail.into();
        status.updated_at = Utc::now().to_rfc3339();
        tracing::info!(state, detail = %status.detail);
        drop(status);
        self.tray_changed.notify_one();
    }

    pub async fn server_state(&self, server: &RemoteServer, state: &str, detail: impl Into<String>) {
        let detail = detail.into();
        let now = Utc::now().to_rfc3339();
        {
            let mut map = self.server_statuses.write().await;
            let entry = map
                .entry(server.id.clone())
                .or_insert_with(|| default_server_status(server));
            entry.name = server.name.clone();
            entry.url = server.url.clone();
            entry.enabled = server.enabled;
            entry.state = state.into();
            entry.detail = detail.clone();
            entry.updated_at = now;
        }
        tracing::info!(server = %server.id, state, detail = %detail);
        self.refresh_aggregate_status().await;
    }

    pub async fn set_server_auth_info(&self, server: &RemoteServer, verification_uri: String, user_code: String) {
        {
            let mut map = self.server_statuses.write().await;
            let entry = map
                .entry(server.id.clone())
                .or_insert_with(|| default_server_status(server));
            entry.verification_uri = verification_uri;
            entry.user_code = user_code;
            entry.updated_at = Utc::now().to_rfc3339();
        }
        self.refresh_aggregate_status().await;
    }

    pub async fn set_server_device_id(&self, server: &RemoteServer, device_id: String) {
        {
            let mut map = self.server_statuses.write().await;
            let entry = map
                .entry(server.id.clone())
                .or_insert_with(|| default_server_status(server));
            entry.device_id = device_id;
            entry.updated_at = Utc::now().to_rfc3339();
        }
        self.refresh_aggregate_status().await;
    }

    pub async fn refresh_aggregate_status(&self) {
        let settings = self.settings.read().await.clone();
        let map = self.server_statuses.read().await;
        let ordered: Vec<ServerStatus> = settings
            .servers
            .iter()
            .filter_map(|s| map.get(&s.id).cloned())
            .collect();

        let priority = |state: &str| -> u8 {
            match state {
                "online" => 6,
                "authorizing" => 5,
                "connecting" => 4,
                "reconnecting" => 3,
                "error" => 2,
                _ => 1,
            }
        };

        let online_count = ordered.iter().filter(|s| s.state == "online").count();
        let enabled_count = ordered.iter().filter(|s| s.enabled).count();
        let best = ordered.iter().max_by_key(|s| priority(&s.state));
        let auth_entry = ordered.iter().find(|s| !s.verification_uri.is_empty());

        let (state, detail, device_id, verification_uri, user_code) = match best {
            Some(b) => {
                let agg_detail = if enabled_count > 1 && online_count > 0 {
                    format!("{online_count}/{enabled_count} 个服务端在线")
                } else {
                    b.detail.clone()
                };
                let dev_id = ordered
                    .iter()
                    .find(|s| s.state == "online" && !s.device_id.is_empty())
                    .or_else(|| ordered.iter().find(|s| !s.device_id.is_empty()))
                    .map(|s| s.device_id.clone())
                    .unwrap_or_default();
                let (uri, code) = auth_entry
                    .map(|a| (a.verification_uri.clone(), a.user_code.clone()))
                    .unwrap_or_default();
                (b.state.clone(), agg_detail, dev_id, uri, code)
            }
            None => ("stopped".into(), String::new(), String::new(), String::new(), String::new()),
        };

        {
            let mut status = self.status.write().await;
            status.state = state;
            status.detail = detail;
            status.device_id = device_id;
            status.verification_uri = verification_uri;
            status.user_code = user_code;
            status.updated_at = Utc::now().to_rfc3339();
        }
        self.tray_changed.notify_one();
    }

    pub async fn server_status_list(&self) -> Vec<ServerStatus> {
        let settings = self.settings.read().await.clone();
        let map = self.server_statuses.read().await;
        settings
            .servers
            .iter()
            .map(|s| map.get(&s.id).cloned().unwrap_or_else(|| default_server_status(s)))
            .collect()
    }

    pub async fn event(&self, event: Value) {
        let mut events = self.events.lock().await;
        events.push_back(event);
        while events.len() > 100 {
            events.pop_front();
        }
    }

    pub async fn start_server(self: &Arc<Self>, server: RemoteServer) {
        let mut remotes = self.remotes.lock().await;
        if remotes.get(&server.id).is_some_and(|(_, handle)| !handle.is_finished()) {
            return;
        }
        let cancel = self.shutdown.child_token();
        let app = self.clone();
        let task_cancel = cancel.clone();
        let srv = server.clone();
        let id = server.id.clone();
        let handle = tokio::spawn(async move {
            let result = crate::remote::run_server(app.clone(), srv.clone(), task_cancel).await;
            if let Err(error) = &result {
                app.server_state(&srv, "error", format!("{error:#}")).await;
            }
            result
        });
        remotes.insert(id, (cancel, handle));
    }

    pub async fn stop_server(&self, server_id: &str) -> Result<()> {
        let removed = self.remotes.lock().await.remove(server_id);
        let server = self
            .settings
            .read()
            .await
            .servers
            .iter()
            .find(|s| s.id == server_id)
            .cloned();
        if let Some((cancel, task)) = removed {
            cancel.cancel();
            if let Err(error) = task.await? {
                if let Some(srv) = server {
                    self.server_state(&srv, "stopped", format!("远程连接已停止，最后错误：{error:#}")).await;
                }
                return Ok(());
            }
        }
        if let Some(srv) = server {
            self.server_state(&srv, "stopped", "远程连接已停止").await;
        }
        Ok(())
    }

    pub async fn start(self: &Arc<Self>) {
        let servers = self.settings.read().await.servers.clone();
        for server in servers {
            if server.enabled {
                self.start_server(server).await;
            }
        }
    }

    pub async fn stop(&self) -> Result<()> {
        let running: Vec<(String, CancellationToken, tokio::task::JoinHandle<Result<()>>)> = {
            let mut remotes = self.remotes.lock().await;
            remotes.drain().map(|(id, (c, t))| (id, c, t)).collect()
        };
        let servers = self.settings.read().await.servers.clone();
        for (_, cancel, _) in &running {
            cancel.cancel();
        }
        for (id, _, task) in running {
            let server = servers.iter().find(|s| s.id == id).cloned();
            match task.await? {
                Ok(()) => {
                    if let Some(srv) = server {
                        self.server_state(&srv, "stopped", "远程连接已停止").await;
                    }
                }
                Err(error) => {
                    if let Some(srv) = server {
                        self.server_state(&srv, "stopped", format!("远程连接已停止，最后错误：{error:#}")).await;
                    }
                }
            }
        }
        // Ensure all configured servers reflect stopped when stop() completes
        for srv in &servers {
            let cur = self.server_statuses.read().await.get(&srv.id).map(|s| s.state.clone());
            if cur.as_deref() != Some("stopped") {
                self.server_state(srv, "stopped", "远程连接已停止").await;
            }
        }
        Ok(())
    }

    pub async fn apply_settings(self: &Arc<Self>, mut new_settings: Settings) -> Result<()> {
        new_settings.normalize();
        new_settings.validate()?;
        let old_settings = self.settings.read().await.clone();

        let global_changed = old_settings.device_name != new_settings.device_name
            || old_settings.proxy_enabled != new_settings.proxy_enabled
            || old_settings.proxy != new_settings.proxy
            || old_settings.no_proxy != new_settings.no_proxy
            || old_settings.prevent_sleep != new_settings.prevent_sleep;

        if new_settings.start_at_login != old_settings.start_at_login {
            crate::platform::autostart(new_settings.start_at_login, &self.dir)?;
        }

        let was_running: HashSet<String> = {
            let remotes = self.remotes.lock().await;
            remotes
                .iter()
                .filter(|(_, (_, h))| !h.is_finished())
                .map(|(id, _)| id.clone())
                .collect()
        };
        let any_running = !was_running.is_empty();

        // Determine which servers to stop
        let new_map: HashMap<String, RemoteServer> = new_settings
            .servers
            .iter()
            .map(|s| (s.id.clone(), s.clone()))
            .collect();

        for old_srv in &old_settings.servers {
            let need_stop = match new_map.get(&old_srv.id) {
                None => true,
                Some(new_srv) => global_changed || !new_srv.enabled || new_srv.url != old_srv.url,
            };
            if need_stop && was_running.contains(&old_srv.id) {
                self.stop_server(&old_srv.id).await?;
            }
        }

        atomic_json(&self.dir.join("settings.json"), &new_settings)?;
        *self.settings.write().await = new_settings.clone();

        // Sync server_statuses keys with new_settings.servers
        {
            let mut statuses = self.server_statuses.write().await;
            statuses.retain(|id, _| new_map.contains_key(id));
            for srv in &new_settings.servers {
                let entry = statuses.entry(srv.id.clone()).or_insert_with(|| default_server_status(srv));
                entry.name = srv.name.clone();
                entry.url = srv.url.clone();
                entry.enabled = srv.enabled;
                if !srv.enabled {
                    entry.state = "stopped".into();
                    entry.detail = "服务端已禁用".into();
                }
            }
        }

        // Start servers that were running (if global changed / url changed) or newly enabled while running
        for new_srv in &new_settings.servers {
            if !new_srv.enabled {
                continue;
            }
            let old_srv = old_settings.servers.iter().find(|s| s.id == new_srv.id);
            let should_start = match old_srv {
                None => any_running || new_settings.auto_connect,
                Some(o) => {
                    if was_running.contains(&new_srv.id) {
                        global_changed || o.url != new_srv.url
                    } else {
                        !o.enabled && (any_running || new_settings.auto_connect)
                    }
                }
            };
            if should_start {
                self.start_server(new_srv.clone()).await;
            }
        }

        self.refresh_aggregate_status().await;
        Ok(())
    }

    pub async fn open_gui(&self) -> Result<()> {
        let mut slot = self.gui.lock().await;
        if let Some(gui) = slot.as_ref() {
            if !gui.task.is_finished() {
                self.gui_generation.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
                return Ok(());
            }
        }
        if let Some(gui) = slot.take() {
            gui.task.await??;
        }
        let executable = crate::platform::gui_executable()?;
        let mut command = tokio::process::Command::new(&executable);
        #[cfg(windows)]
        command.current_dir(executable.parent().context("GUI executable directory missing")?);
        let mut child = command
            .env("DC_DESCRIPTOR", self.dir.join("control.json"))
            .kill_on_drop(true)
            .spawn()?;
        let cancel = self.shutdown.child_token();
        let stopped = cancel.clone();
        let task = tokio::spawn(async move {
            tokio::select! {
                result = child.wait() => Ok(result?),
                _ = stopped.cancelled() => {
                    if child.try_wait()?.is_none() { child.kill().await?; }
                    Ok(child.wait().await?)
                }
            }
        });
        *slot = Some(GuiProcess { cancel, task });
        Ok(())
    }

    pub async fn set_settings(&self, mut settings: Settings) -> Result<()> {
        settings.normalize();
        settings.validate()?;
        if settings.start_at_login != self.settings.read().await.start_at_login {
            crate::platform::autostart(settings.start_at_login, &self.dir)?;
        }
        atomic_json(&self.dir.join("settings.json"), &settings)?;
        *self.settings.write().await = settings;
        Ok(())
    }
}
