//! First-party stable mobile release metadata. No startup blocking, no silent install.
use std::{path::PathBuf, sync::{Arc,Mutex}, time::{Duration,Instant}};

const API: &str = "https://api.github.com/repos/kienit2407/vyn-music/releases/latest";
const BASE: &str = "https://github.com/kienit2407/vyn-music/releases";
#[cfg(all(target_os = "android", target_arch = "arm"))]
const APK_NAME: &str = "Vyn-Android-armeabi-v7a-release.apk";
#[cfg(not(all(target_os = "android", target_arch = "arm")))]
const APK_NAME: &str = "Vyn-Android-arm64-release.apk";
const IPA_NAME: &str = "Vyn-iOS-unsigned.ipa";
const MAX_ASSET: u64 = 200*1024*1024;
const MAX_METADATA: usize = 256*1024;
const AUTO_INTERVAL: Duration = Duration::from_secs(15*60);
pub const CURRENT: &str = env!("CARGO_PKG_VERSION");

#[derive(Clone,Copy,Debug,PartialEq,Eq,PartialOrd,Ord)]
struct Version(u32,u32,u32);
fn stable(s:&str)->Option<Version> {
    let mut p=s.split('.');
    let mut next=|| {
        let n=p.next()?;
        if n.is_empty() || n.len()>9 || !n.bytes().all(|x|x.is_ascii_digit())
            || n.len()>1 && n.starts_with('0') { return None; }
        n.parse::<u32>().ok()
    };
    let v=Version(next()?,next()?,next()?);
    if p.next().is_some() {None} else {Some(v)}
}
fn should_offer(version:&str,usable:bool,seen:Option<&str>)->bool {
    usable && seen!=Some(version)
}
fn tag_version(tag:&str)->Option<&str> {
    let v=tag.strip_prefix('v')?;
    stable(v)?;
    Some(v)
}
fn exact_asset_url(version:&str,name:&str)->String {
    format!("{BASE}/download/v{version}/{name}")
}
fn digest(s:&str)->Option<String> {
    let h=s.strip_prefix("sha256:")?;
    (h.len()==64 && h.bytes().all(|b|b.is_ascii_hexdigit())).then(||h.to_ascii_lowercase())
}
#[derive(Clone,Debug)]
pub struct Asset { pub url:String, pub sha256:String, pub size:u64 }
#[derive(Clone,Debug)]
pub struct Release {
    pub version:String, pub notes:String,
    pub apk:Option<Asset>, pub ipa:Option<Asset>,
}
impl Release {
    pub fn page(&self)->String {format!("{BASE}/tag/v{}",self.version)}
    pub fn usable(&self)->bool {
        #[cfg(target_os="android")] { self.apk.is_some() }
        #[cfg(target_os="ios")] { self.ipa.is_some() }
        #[cfg(not(any(target_os="ios",target_os="android")))] {self.apk.is_some()||self.ipa.is_some()}
    }
}
#[derive(Clone,Debug)]
pub enum Status {
    Idle,
    Checking,
    Current(Option<String>),
    Available(Release),
    CheckFailed,
    Downloading(Release,u8),
    Ready(Release,PathBuf),
    DownloadFailed(Release),
    PermissionRequired(Release,PathBuf),
    InstallerOpened(Release,PathBuf),
}

fn asset(v:&serde_json::Value,version:&str,name:&str)->Option<Asset> {
    let a=v.get("assets")?.as_array()?;
    let mut matching=a.iter().filter(|a|a.get("name").and_then(|v|v.as_str())==Some(name));
    let a=matching.next()?;
    if matching.next().is_some(){return None;}
    let url=exact_asset_url(version,name);
    if a.get("browser_download_url")?.as_str()? != url {return None;}
    let size=a.get("size")?.as_u64()?;
    if size==0 || size>MAX_ASSET {return None;}
    let sha256=digest(a.get("digest")?.as_str()?)?;
    Some(Asset{url,sha256,size})
}

fn parse_release(v:serde_json::Value,current:&str)->Result<Status,()> {
    if v.get("draft").and_then(|v|v.as_bool())!=Some(false)
        || v.get("prerelease").and_then(|v|v.as_bool())!=Some(false) {return Err(());}
    let version=tag_version(v.get("tag_name").and_then(|v|v.as_str()).ok_or(())?).ok_or(())?;
    let latest=stable(version).ok_or(())?;
    let installed=stable(current).ok_or(())?;
    if latest<=installed {return Ok(Status::Current(Some(version.to_owned())));}
    // Changelog is untrusted plain text, bounded; never interpret its links or markup.
    let notes=v.get("body").and_then(|v|v.as_str()).unwrap_or("")
        .chars().filter(|c|!c.is_control()||*c=='\n'||*c=='\t').take(4000).collect();
    Ok(Status::Available(Release {
        version:version.to_owned(), notes,
        apk:asset(&v,version,APK_NAME),
        ipa:asset(&v,version,IPA_NAME),
    }))
}
fn client(download:bool)->Result<reqwest::Client,()> {
    let redirect=if download {
        reqwest::redirect::Policy::custom(|attempt|{
            if attempt.previous().len()>=4 || !allowed_asset_redirect(attempt.url()) {attempt.stop()}
            else {attempt.follow()}
        })
    } else {reqwest::redirect::Policy::none()};
    reqwest::Client::builder().user_agent("Vyn-Releases")
        .redirect(redirect).connect_timeout(Duration::from_secs(10))
        .timeout(if download {Duration::from_secs(300)} else {Duration::from_secs(15)})
        .build().map_err(|_|())
}
fn allowed_asset_redirect(u:&url::Url)->bool {
    u.scheme()=="https" && u.username().is_empty() && u.password().is_none()
        && u.port().is_none()
        && matches!(u.host_str(),Some("release-assets.githubusercontent.com"|"objects.githubusercontent.com"))
}
async fn latest()->Result<Status,()> {
    let mut response=client(false)?.get(API).header("Accept","application/vnd.github+json")
        .header("X-GitHub-Api-Version","2022-11-28").send().await.map_err(|_|())?;
    if response.status()==reqwest::StatusCode::NOT_FOUND {return Ok(Status::Current(None));}
    if !response.status().is_success() || response.content_length().is_some_and(|n|n>MAX_METADATA as u64) {return Err(());}
    let mut data=Vec::new();
    while let Some(chunk)=response.chunk().await.map_err(|_|())? {
        if data.len().saturating_add(chunk.len())>MAX_METADATA {return Err(());}
        data.extend_from_slice(&chunk);
    }
    parse_release(serde_json::from_slice(&data).map_err(|_|())?,CURRENT)
}
fn runtime()->Result<tokio::runtime::Runtime,()> {
    tokio::runtime::Builder::new_current_thread().enable_all().build().map_err(|_|())
}
fn write_state(shared:&Arc<Mutex<Status>>,status:Status,ctx:&egui::Context) {
    *shared.lock().unwrap_or_else(|e|e.into_inner())=status;
    ctx.request_repaint();
}

pub struct Updater {
    shared:Arc<Mutex<Status>>,
    foreground:bool,
    last_auto:Option<Instant>,
    last_check:Option<Instant>,
    auto_offer:bool,
    pub popup:bool,
}
impl Default for Updater {
    fn default()->Self {
        Self{shared:Arc::new(Mutex::new(Status::Idle)),foreground:false,last_auto:None,last_check:None,
            auto_offer:false,popup:false}
    }
}
impl Updater {
    pub fn state(&self)->Status {self.shared.lock().unwrap_or_else(|e|e.into_inner()).clone()}
    fn busy(&self)->bool {matches!(self.state(),Status::Checking|Status::Downloading(..))}
    pub fn tick(&mut self,ctx:&egui::Context,foreground:bool,online:bool,automatic:bool) {
        let visible=foreground&&online;
        let became=visible&&!self.foreground;
        self.foreground=visible;
        if automatic && became && !self.popup
            && self.last_auto.is_none_or(|at|at.elapsed()>=AUTO_INTERVAL)
            && !self.busy() && !matches!(self.state(),Status::Ready(..)|Status::PermissionRequired(..)|Status::InstallerOpened(..))
        {
            self.last_auto=Some(Instant::now());
            self.check(ctx,true,online);
        }
    }
    pub fn check(&mut self,ctx:&egui::Context,automatic:bool,online:bool) {
        if self.busy()||!online{return;}
        if self.last_check.is_some_and(|at|at.elapsed()<Duration::from_secs(3)){return;}
        self.last_check=Some(Instant::now());
        self.auto_offer=automatic;
        self.popup=false;
        write_state(&self.shared,Status::Checking,ctx);
        let shared=self.shared.clone();let wake=ctx.clone();
        if std::thread::Builder::new().name("vyn-release-check".into()).spawn(move||{
            let result=runtime().and_then(|rt|rt.block_on(latest())).unwrap_or(Status::CheckFailed);
            write_state(&shared,result,&wake);
        }).is_err(){write_state(&self.shared,Status::CheckFailed,ctx);}
    }
    pub fn maybe_offer(&mut self,seen:Option<&str>)->bool {
        if self.popup{return true;}
        if !self.auto_offer{return false;}
        if let Status::Available(r)=self.state() {
            self.auto_offer=false;
            if should_offer(&r.version,r.usable(),seen){self.popup=true;}
        }
        self.popup
    }
    pub fn dismiss(&mut self){self.auto_offer=false;self.popup=false;}
    #[cfg(target_os="android")]
    pub fn start_download(&mut self,release:Release,ctx:&egui::Context,online:bool) {
        if self.busy()||!online||release.apk.is_none(){return;}
        write_state(&self.shared,Status::Downloading(release.clone(),0),ctx);
        let shared=self.shared.clone();let wake=ctx.clone();let failed=release.clone();
        if std::thread::Builder::new().name("vyn-update-download".into()).spawn(move||{
            let result=runtime().and_then(|rt|rt.block_on(download(&release,&shared,&wake)));
            write_state(&shared,match result{Ok(path)=>Status::Ready(release,path),Err(())=>Status::DownloadFailed(release)},&wake);
        }).is_err(){write_state(&self.shared,Status::DownloadFailed(failed),ctx);}
    }
    #[cfg(target_os="android")]
    pub fn install(&mut self,release:Release,path:PathBuf,ctx:&egui::Context) {
        let Some(a)=&release.apk else{return;};
        let result=crate::android_update::handoff(&path,&a.sha256,&release.version);
        let state=match result {
            Ok(crate::android_update::InstallOutcome::InstallerOpened)=>Status::InstallerOpened(release,path),
            Ok(crate::android_update::InstallOutcome::PermissionRequired)=>Status::PermissionRequired(release,path),
            Err(_)=>Status::DownloadFailed(release),
        };
        write_state(&self.shared,state,ctx);
    }
}

#[cfg(target_os="android")]
async fn download(release:&Release,shared:&Arc<Mutex<Status>>,ctx:&egui::Context)->Result<PathBuf,()> {
    use sha2::{Digest,Sha256};
    use std::io::Write;
    let a=release.apk.as_ref().ok_or(())?;
    if a.url!=exact_asset_url(&release.version,APK_NAME) || a.size==0||a.size>MAX_ASSET {return Err(());}
    let root=crate::data_dir().canonicalize().map_err(|_|())?;
    let base=root.join("cache");
    if base.canonicalize().map_err(|_|())?!=base{return Err(());}
    let dir=base.join("vyn-updates");
    std::fs::create_dir_all(&dir).map_err(|_|())?;
    let expected=base.join("vyn-updates");
    if dir.canonicalize().map_err(|_|())?!=expected{return Err(());}
    let path=dir.join("vyn-update.apk");
    if std::fs::symlink_metadata(&path).is_ok_and(|m|!m.is_file()||m.file_type().is_symlink()) {return Err(());}
    let mut file=tempfile::NamedTempFile::new_in(&dir).map_err(|_|())?;
    let mut response=client(true)?.get(&a.url).send().await.map_err(|_|())?;
    if !response.status().is_success() || (!allowed_asset_redirect(response.url())&&response.url().as_str()!=a.url)
        || response.content_length().is_some_and(|size|size!=a.size) {return Err(());}
    let mut hash=Sha256::new();let mut count=0u64;let mut last=0u8;
    while let Some(chunk)=response.chunk().await.map_err(|_|())? {
        count=count.checked_add(chunk.len() as u64).ok_or(())?;
        if count>a.size||count>MAX_ASSET{return Err(());}
        hash.update(&chunk);file.write_all(&chunk).map_err(|_|())?;
        let p=(count*100/a.size) as u8;
        if p>=last.saturating_add(5){last=p;write_state(shared,Status::Downloading(release.clone(),p.min(99)),ctx);}
    }
    if count!=a.size||format!("{:x}",hash.finalize())!=a.sha256{return Err(());}
    file.as_file().sync_all().map_err(|_|())?;
    file.persist(&path).map_err(|_|())?;
    Ok(path)
}

#[cfg(target_os="ios")]
pub fn open_ios(release:&Release) {
    // Official SideStore source URL. The application never downloads/signs/installs an IPA.
    let source="https://github.com/kienit2407/vyn-music/releases/latest/download/vyn-sidestore.json";
    let Ok(primary)=std::ffi::CString::new(format!("sidestore://source?{}",url::form_urlencoded::Serializer::new(String::new()).append_pair("url",source).finish())) else{return;};
    let Ok(fallback)=std::ffi::CString::new(release.page()) else{return;};
    unsafe extern "C" {fn vyn_open_sidestore_update(primary:*const std::ffi::c_char,fallback:*const std::ffi::c_char);}
    unsafe{vyn_open_sidestore_update(primary.as_ptr(),fallback.as_ptr());}
}

#[cfg(test)]
mod tests {
    use super::*;
    fn fixture(tag:&str)->serde_json::Value {
        let v=tag.strip_prefix('v').unwrap_or(tag);
        serde_json::json!({"tag_name":tag,"draft":false,"prerelease":false,"body":"Example notes","assets":[
            {"name":APK_NAME,"browser_download_url":exact_asset_url(v,APK_NAME),"digest":format!("sha256:{}","a".repeat(64)),"size":100},
            {"name":IPA_NAME,"browser_download_url":exact_asset_url(v,IPA_NAME),"digest":format!("sha256:{}","b".repeat(64)),"size":100}
        ]})
    }
    #[test] fn stable_only_and_numeric(){
        assert!(stable("1.10.0")>stable("1.9.9"));
        for v in ["v1.0.0","1.0","1.0.0-beta","01.0.0","1.0.0+build","1.0.0.0","1.-1.0","1.0."]{assert!(stable(v).is_none());}
        assert_eq!(tag_version("v1.0.1"),Some("1.0.1"));
    }
    #[test] fn mock_latest_and_checksums(){
        assert!(matches!(parse_release(fixture("v1.0.0"),"1.0.0"),Ok(Status::Current(_))));
        let Ok(Status::Available(r))=parse_release(fixture("v1.0.1"),"1.0.0") else{panic!()};
        assert_eq!(r.apk.unwrap().sha256,"a".repeat(64));
        let mut draft=fixture("v1.0.1");draft["draft"]=true.into();assert!(parse_release(draft,"1.0.0").is_err());
        let mut pre=fixture("v1.0.1");pre["prerelease"]=true.into();assert!(parse_release(pre,"1.0.0").is_err());
        let mut bad=fixture("v1.0.1");bad["assets"][0]["digest"]="sha256:bad".into();
        let Ok(Status::Available(r))=parse_release(bad,"1.0.0") else{panic!()};assert!(r.apk.is_none());
        let mut wrong=fixture("v1.0.1");wrong["assets"][0]["browser_download_url"]="https://evil.example/x.apk".into();
        let Ok(Status::Available(r))=parse_release(wrong,"1.0.0") else{panic!()};assert!(r.apk.is_none());
        let mut dup=fixture("v1.0.1");let clone=dup["assets"][0].clone();dup["assets"].as_array_mut().unwrap().push(clone);
        let Ok(Status::Available(r))=parse_release(dup,"1.0.0") else{panic!()};assert!(r.apk.is_none());
    }
    #[test] fn redirect_not_arbitrary(){
        for u in ["http://release-assets.githubusercontent.com/a","https://evil.com/a","https://github.com/other/a","https://user@release-assets.githubusercontent.com/a","https://release-assets.githubusercontent.com:444/a"]{
            assert!(!allowed_asset_redirect(&url::Url::parse(u).unwrap()));
        }
        assert!(allowed_asset_redirect(&url::Url::parse("https://release-assets.githubusercontent.com/a").unwrap()));
    }
}
