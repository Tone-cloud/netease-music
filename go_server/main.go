package main

import (
	"crypto/md5"
	"crypto/rand"
	"encoding/json"
	"fmt"
	"io"
	"math/big"
	"net/http"
	"net/http/cookiejar"
	"net/url"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"time"
)

var (
	client    *http.Client
	cookieJar *cookiejar.Jar
	mu        sync.Mutex

	// ── 用户信息离线缓存（登录态/详情/等级/歌单）──
	// 离线或手动开启「离线模式」时，用户相关接口直接读缓存返回，
	// 联网后自动用最新数据更新缓存，实现「保持登录状态」。
	userCacheMu sync.Mutex
	userCache   = map[string]json.RawMessage{} // key: login_status / user_playlist / user_detail / user_level
	offlineMode = false                        // 持久化的离线模式开关
)

// 用户缓存文件路径（与 cookies.json 同目录，随插件安装）
func userCachePath() string {
	exe, err := os.Executable()
	if err != nil {
		return "user_cache.json"
	}
	return filepath.Join(filepath.Dir(exe), "user_cache.json")
}

func loadUserCache() {
	userCacheMu.Lock()
	defer userCacheMu.Unlock()
	data, err := os.ReadFile(userCachePath())
	if err != nil {
		return
	}
	var disk struct {
		Offline bool                       `json:"offline"`
		Cache   map[string]json.RawMessage `json:"cache"`
	}
	if json.Unmarshal(data, &disk) != nil {
		return
	}
	if disk.Cache != nil {
		userCache = disk.Cache
	}
	offlineMode = disk.Offline
	fmt.Printf("[offline] 用户缓存已加载 %d 项, 离线模式: %v\n", len(userCache), offlineMode)
}

func saveUserCache() {
	userCacheMu.Lock()
	defer userCacheMu.Unlock()
	disk := struct {
		Offline bool                       `json:"offline"`
		Cache   map[string]json.RawMessage `json:"cache"`
	}{Offline: offlineMode, Cache: userCache}
	data, _ := json.Marshal(disk)
	os.WriteFile(userCachePath(), data, 0644)
}

func clearUserCache() {
	userCacheMu.Lock()
	userCache = map[string]json.RawMessage{}
	offlineMode = false
	userCacheMu.Unlock()
	saveUserCache()
}

// 用户相关接口统一出口：
//
//	离线模式开启 → 只读缓存，不请求上游（避免离线时 30s 超时等待）；
//	离线模式关闭 → 先请求上游并更新缓存，上游失败时回退缓存兜底。
func serveUserEndpoint(w http.ResponseWriter, key string, fetch func() ([]byte, error)) {
	userCacheMu.Lock()
	offline := offlineMode
	userCacheMu.Unlock()

	if offline {
		writeUserCache(w, key)
		return
	}

	data, err := fetch()
	if err == nil {
		userCacheMu.Lock()
		userCache[key] = json.RawMessage(data)
		userCacheMu.Unlock()
		saveUserCache()
		w.Header().Set("Content-Type", "application/json; charset=utf-8")
		w.Write(data)
		return
	}
	// 上游不可达（断网等）：缓存兜底，注入 offline 标记
	writeUserCache(w, key)
}

// 从缓存读取并注入 offline 标记后返回
func writeUserCache(w http.ResponseWriter, key string) {
	userCacheMu.Lock()
	raw, ok := userCache[key]
	userCacheMu.Unlock()
	if !ok {
		writeError(w, "离线且无缓存数据")
		return
	}
	var obj map[string]interface{}
	if json.Unmarshal(raw, &obj) != nil || obj == nil {
		obj = map[string]interface{}{}
	}
	obj["offline"] = true
	obj["cachedAt"] = time.Now().Format("2006-01-02 15:04")
	out, _ := json.Marshal(obj)
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.Write(out)
}

const (
	listenAddr        = "127.0.0.1:8002"
	baseAPI           = "https://music.163.com"
	musicDir          = "/userdisk/Music/netease"
	cacheDir          = "/userdisk/Music/netease/cache"
	localMusicRoot    = "/userdisk/Music"
	searchHistoryFile = "/userdisk/Music/netease/search_history.json"
)

// ── 批量下载管理器 ──
type BatchTask struct {
	ID     int64  `json:"id"`
	Name   string `json:"name"`
	Artist string `json:"artist"`
	Folder string `json:"folder"`
}

type BatchStatus struct {
	Running      bool   `json:"running"`
	Total        int    `json:"total"`
	Done         int    `json:"done"`
	Failed       int    `json:"failed"`
	Skipped      int    `json:"skipped"`
	CurrentIdx   int    `json:"currentIdx"`
	CurrentName  string `json:"currentName"`
	CurrentSize  int64  `json:"currentSize"`
	CurrentTotal int64  `json:"currentTotal"`
	Finished     bool   `json:"finished"`
	Cancelled    bool   `json:"cancelled"`
}

type TransferStatus struct {
	Action    string  `json:"action"`
	FileName  string  `json:"fileName"`
	Total     int64   `json:"total"`
	Done      int64   `json:"done"`
	Percent   float64 `json:"percent"`
	Running   bool    `json:"running"`
	Finished  bool    `json:"finished"`
	Error     string  `json:"error"`
	UpdatedAt int64   `json:"updatedAt"`
}

var (
	batchMu        sync.Mutex
	batchTasks     []BatchTask
	batchIdx       int
	batchStatus    BatchStatus
	batchCancel    bool
	batchRunning   bool
	transferMu     sync.Mutex
	transferStatus TransferStatus
)

func startBatchDownload(tasks []BatchTask) {
	batchMu.Lock()
	if batchRunning {
		batchMu.Unlock()
		return
	}
	batchTasks = tasks
	batchIdx = 0
	batchCancel = false
	batchStatus = BatchStatus{
		Running:     true,
		Total:       len(tasks),
		CurrentIdx:  0,
		CurrentName: "",
		Finished:    false,
		Cancelled:   false,
	}
	batchRunning = true
	batchMu.Unlock()

	go func() {
		for {
			batchMu.Lock()
			if batchCancel || batchIdx >= len(batchTasks) {
				batchRunning = false
				batchStatus.Running = false
				batchStatus.Finished = !batchCancel
				batchStatus.Cancelled = batchCancel
				batchMu.Unlock()
				return
			}
			task := batchTasks[batchIdx]
			batchStatus.CurrentIdx = batchIdx
			batchStatus.CurrentName = task.Name
			batchStatus.CurrentSize = 0
			batchStatus.CurrentTotal = 0
			batchMu.Unlock()

			// 执行下载
			err := downloadSong(task.ID, task.Name, task.Artist, task.Folder, batchIdx+1)
			batchMu.Lock()
			if err != nil {
				if strings.Contains(err.Error(), "已存在") {
					batchStatus.Skipped++
				} else {
					batchStatus.Failed++
					fmt.Printf("[batch] 下载失败 %s: %v\n", task.Name, err)
				}
			} else {
				batchStatus.Done++
			}
			batchIdx++
			batchMu.Unlock()
		}
	}()
}

func downloadSong(id int64, name, artist, folder string, trackIndex int) error {
	safeName := sanitizeFilename(name)
	if safeName == "" {
		safeName = fmt.Sprintf("%d", id)
	}
	targetDir := musicDir
	if safeFolder := sanitizeFilename(folder); safeFolder != "" {
		targetDir = filepath.Join(musicDir, safeFolder)
	}
	os.MkdirAll(targetDir, 0755)
	dlFile := filepath.Join(targetDir, safeName+".mp3")
	lrcFile := strings.TrimSuffix(dlFile, filepath.Ext(dlFile)) + ".lrc"
	// 检查是否已下载
	if _, err := os.Stat(dlFile); err == nil {
		writeDownloadedSongMetadata(fmt.Sprintf("%d", id), name, artist, dlFile, trackIndex)
		// 已下载过的歌曲补齐缺失的同名歌词
		if err := ensureLyricFile(fmt.Sprintf("%d", id), lrcFile); err != nil {
			fmt.Printf("[batch] 歌词补齐失败 %s: %v\n", name, err)
		}
		return fmt.Errorf("已存在")
	}
	// 获取地址
	body := fmt.Sprintf(`{"ids":"[%d]","level":"standard","encodeType":"mp3"}`, id)
	data, err := weapiPost("/weapi/song/enhance/player/url/v1", body)
	if err != nil {
		return err
	}
	var result map[string]interface{}
	json.Unmarshal(data, &result)
	songs, _ := result["data"].([]interface{})
	if len(songs) == 0 {
		return fmt.Errorf("无法获取播放地址")
	}
	song := songs[0].(map[string]interface{})
	songUrl, _ := song["url"].(string)
	if songUrl == "" {
		return fmt.Errorf("歌曲无可用播放地址")
	}
	if err := downloadFile(songUrl, dlFile); err != nil {
		return err
	}
	if err := writeDownloadedSongMetadata(fmt.Sprintf("%d", id), name, artist, dlFile, trackIndex); err != nil {
		return err
	}
	// 同时下载同名歌词文件，放在与音频相同的目录
	if err := downloadLyricFile(fmt.Sprintf("%d", id), lrcFile); err != nil {
		fmt.Printf("[batch] 歌词下载失败 %s: %v\n", name, err)
	}
	return nil
}

func writeDownloadedSongMetadata(id, name, artist, audioPath string, trackIndex int) error {
	metadata := map[string]interface{}{
		"id":     id,
		"name":   name,
		"artist": artist,
		"index":  trackIndex,
	}
	data, err := json.Marshal(metadata)
	if err != nil {
		return err
	}
	metadataPath := strings.TrimSuffix(audioPath, filepath.Ext(audioPath)) + ".json"
	return os.WriteFile(metadataPath, data, 0644)
}

// readLocalSongID 读取音频同名 .json 元数据里的歌曲 id（读不到返回空串）
func readLocalSongID(audioPath string) string {
	metadataPath := strings.TrimSuffix(audioPath, filepath.Ext(audioPath)) + ".json"
	data, err := os.ReadFile(metadataPath)
	if err != nil {
		return ""
	}
	var meta struct {
		ID string `json:"id"`
	}
	if json.Unmarshal(data, &meta) != nil {
		return ""
	}
	return meta.ID
}

// flattenLegacySongFolders 把历史遗留的「单曲独立目录」里的文件搬回音乐根目录。
// 旧版单曲下载会建 /userdisk/Music/netease/<歌名>/<歌名>.mp3，
// 导致多首单曲分属不同目录，播放器无法连续播放。
// 只处理「目录里只有这一首歌」的情况，批量下载的<歌单名>目录不会被动到。
func flattenLegacySongFolders() {
	entries, err := os.ReadDir(musicDir)
	if err != nil {
		return
	}
	moved := 0
	for _, e := range entries {
		if !e.IsDir() {
			continue
		}
		dir := filepath.Join(musicDir, e.Name())
		if filepath.Clean(dir) == filepath.Clean(cacheDir) {
			continue
		}
		files, err := os.ReadDir(dir)
		if err != nil {
			continue
		}
		// 目录里必须存在与目录同名的音频，且没有第二首歌
		srcAudio := filepath.Join(dir, e.Name()+".mp3")
		if fi, err := os.Stat(srcAudio); err != nil || fi.IsDir() {
			continue
		}
		single := true
		for _, f := range files {
			if strings.ToLower(filepath.Ext(f.Name())) == ".mp3" && f.Name() != e.Name()+".mp3" {
				single = false
				break
			}
		}
		if !single {
			continue
		}
		destBase := filepath.Join(musicDir, e.Name())
		if _, err := os.Stat(destBase + ".mp3"); err == nil {
			continue // 根目录已有同名文件，跳过避免覆盖
		}
		for _, ext := range []string{".mp3", ".lrc", ".json"} {
			src := filepath.Join(dir, e.Name()+ext)
			if _, err := os.Stat(src); err != nil {
				continue
			}
			if err := os.Rename(src, destBase+ext); err != nil {
				fmt.Printf("[flatten] 移动失败 %s: %v\n", src, err)
			}
		}
		os.Remove(dir) // 空目录才删得掉，非空忽略
		moved++
	}
	if moved > 0 {
		fmt.Printf("[flatten] 已归并 %d 首单曲到 %s\n", moved, musicDir)
	}
}

func getBatchStatus() BatchStatus {
	batchMu.Lock()
	defer batchMu.Unlock()
	return batchStatus
}

func updateTransferStatus(action, fileName string, total, done int64, running bool, errMsg string) {
	transferMu.Lock()
	defer transferMu.Unlock()
	if total > 0 {
		transferStatus.Percent = float64(done) * 100.0 / float64(total)
	} else {
		transferStatus.Percent = 0
	}
	transferStatus.Action = action
	transferStatus.FileName = fileName
	transferStatus.Total = total
	transferStatus.Done = done
	transferStatus.Running = running
	transferStatus.Finished = !running
	transferStatus.Error = errMsg
	transferStatus.UpdatedAt = time.Now().UnixMilli()
}

func getTransferStatus() TransferStatus {
	transferMu.Lock()
	defer transferMu.Unlock()
	return transferStatus
}

func clearTransferStatus() {
	updateTransferStatus("", "", 0, 0, false, "")
}

func cancelBatchDownload() {
	batchMu.Lock()
	batchCancel = true
	batchMu.Unlock()
}

func init() {
	cookieJar, _ = cookiejar.New(nil)
	// 使用标准 http.Client（API 调用无需伪造 TLS 指纹）
	client = &http.Client{
		Jar:     cookieJar,
		Timeout: 30 * time.Second,
	}
	os.MkdirAll(cacheDir, 0755)
	os.MkdirAll(musicDir, 0755)
	// 历史单曲目录归并到音乐根目录，保证同一目录可连续播放
	go flattenLegacySongFolders()
	// 异步清理超过 7 天的缓存文件
	go cleanOldCache()
	// 读取 cookies.json（登录状态）
	loadCookiesFromFile()
	// 读取用户信息缓存（离线模式开关、登录态/详情/等级/歌单）
	loadUserCache()
}

// 从 cookies.json 加载 cookies 到 cookieJar
func loadCookiesFromFile() {
	exePath, err := os.Executable()
	if err != nil {
		return
	}
	cookiePath := filepath.Join(filepath.Dir(exePath), "cookies.json")
	data, err := os.ReadFile(cookiePath)
	if err != nil {
		fmt.Println("[cookies] 未找到 cookies.json，跳过")
		return
	}
	var cookieMap map[string]string
	if err := json.Unmarshal(data, &cookieMap); err != nil {
		fmt.Println("[cookies] 解析 cookies.json 失败:", err)
		return
	}
	url, _ := url.Parse("https://music.163.com")
	var cookies []*http.Cookie
	for name, value := range cookieMap {
		cookies = append(cookies, &http.Cookie{
			Name:   name,
			Value:  value,
			Domain: ".music.163.com",
			Path:   "/",
		})
	}
	cookieJar.SetCookies(url, cookies)
	fmt.Printf("[cookies] 已从 cookies.json 加载 %d 个 cookies\n", len(cookies))
}

func main() {
	http.HandleFunc("/ping", handlePing)
	http.HandleFunc("/search", handleSearch)
	http.HandleFunc("/song/url", handleSongUrl)
	http.HandleFunc("/lyric", handleLyric)
	http.HandleFunc("/lyric/file", handleLocalLyric)
	http.HandleFunc("/playlist/detail", handlePlaylistDetail)
	http.HandleFunc("/recommend/resource", handleRecommend)
	http.HandleFunc("/recommend/songs", handleDailyRecommend)
	http.HandleFunc("/toplist", handleToplist)
	http.HandleFunc("/top/list", handleTopListDetail)
	http.HandleFunc("/login", handleLoginPage)
	http.HandleFunc("/login/status", handleLoginStatus)
	http.HandleFunc("/cookies/import", handleImportCookies)
	http.HandleFunc("/logout", handleLogout)
	http.HandleFunc("/offline/mode", handleOfflineMode)
	http.HandleFunc("/user/playlist", handleUserPlaylist)
	http.HandleFunc("/user/detail", handleUserDetail)
	http.HandleFunc("/user/level", handleUserLevel)
	http.HandleFunc("/user/subcount", handleUserSubcount)
	http.HandleFunc("/personal_fm", handlePersonalFM)
	http.HandleFunc("/record/recent/song", handleRecentSong)
	http.HandleFunc("/like", handleLike)
	http.HandleFunc("/daily_signin", handleDailySignin)
	http.HandleFunc("/scrobble", handleScrobble)
	http.HandleFunc("/download", handleDownload)
	http.HandleFunc("/cache", handleCache)
	http.HandleFunc("/downloads", handleDownloads)
	http.HandleFunc("/download/batch/start", handleBatchStart)
	http.HandleFunc("/download/batch/status", handleBatchStatus)
	http.HandleFunc("/download/batch/cancel", handleBatchCancel)
	http.HandleFunc("/transfer/status", handleTransferStatus)
	http.HandleFunc("/local/list", handleLocalList)
	http.HandleFunc("/local/delete", handleLocalDelete)
	http.HandleFunc("/audio", handleAudioProxy)
	http.HandleFunc("/search/history", handleSearchHistory)

	// 异步初始化 cookie（避免阻塞 server 启动导致插件连接超时）
	go initCookies()

	// 启动独立的登录服务（监听 0.0.0.0:8667，允许外部浏览器访问）
	go startLoginServer()

	fmt.Println("NeteaseMusic server listening on", listenAddr)
	if err := http.ListenAndServe(listenAddr, nil); err != nil {
		fmt.Println("NeteaseMusic server stopped:", err)
	}
}

// 初始化 cookie：获取 NMTID/__csrf 等必需 cookie
func initCookies() {
	// 设置必需的 cookie
	// 这些 cookie 是 weapi 接口必需的
	u, _ := url.Parse("https://music.163.com")
	csrfToken := randomHex(32)
	nmtid := randomString(22)
	cookieJar.SetCookies(u, []*http.Cookie{
		{Name: "__csrf", Value: csrfToken, Path: "/", Domain: ".music.163.com"},
		{Name: "NMTID", Value: nmtid, Path: "/", Domain: ".music.163.com"},
		{Name: "os", Value: "pc", Path: "/", Domain: ".music.163.com"},
	})
	fmt.Println("[cookies] 已初始化 __csrf、NMTID 和 os")
	// 访问首页，让服务器设置更多 cookie
	req, _ := http.NewRequest("GET", "https://music.163.com/", nil)
	req.Header.Set("User-Agent", "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36")
	req.Header.Set("Accept", "text/html,application/xhtml+xml,application/xml;q=0.9,image/avif,image/webp,image/apng,*/*;q=0.8")
	req.Header.Set("Accept-Language", "zh-CN,zh;q=0.9,en;q=0.8")
	resp, err := client.Do(req)
	if err != nil {
		fmt.Println("[cookies] 访问首页失败:", err)
	} else {
		resp.Body.Close()
	}
	cookies := cookieJar.Cookies(u)
	fmt.Printf("[cookies] 初始化完成，获取到 %d 个 cookies\n", len(cookies))
	for _, c := range cookies {
		fmt.Printf("[cookies]   %s 已加载\n", c.Name)
	}
}

// 生成指定长度的十六进制随机串
func randomHex(n int) string {
	const chars = "0123456789abcdef"
	b := make([]byte, n)
	for i := range b {
		num, _ := rand.Int(rand.Reader, big.NewInt(int64(len(chars))))
		b[i] = chars[num.Int64()]
	}
	return string(b)
}

// web cookies 导入服务（监听 8667，浏览器访问）

// 导入 cookies（支持 JSON 格式和字符串格式）

// ── 工具函数 ──

func writeJSON(w http.ResponseWriter, data interface{}) {
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	json.NewEncoder(w).Encode(data)
}

func writeError(w http.ResponseWriter, msg string) {
	writeJSON(w, map[string]interface{}{"code": 500, "msg": msg})
}

// 从 cookie 中获取 _csrf token
func getCsrfToken() string {
	u, _ := url.Parse("https://music.163.com")
	cookies := cookieJar.Cookies(u)
	for _, c := range cookies {
		if c.Name == "__csrf" || c.Name == "_csrf" {
			return c.Value
		}
	}
	return ""
}

// weapi POST 请求
func weapiPost(path, jsonStr string) ([]byte, error) {
	// 从 cookie 中获取 _csrf，加到请求体中（网易云 weapi 接口要求）
	csrf := getCsrfToken()
	if csrf != "" {
		var data map[string]interface{}
		if err := json.Unmarshal([]byte(jsonStr), &data); err == nil {
			data["csrf_token"] = csrf
			if b, err := json.Marshal(data); err == nil {
				jsonStr = string(b)
			}
		}
	}
	params, encSecKey := weapiEncrypt(jsonStr)
	form := url.Values{}
	form.Set("params", params)
	form.Set("encSecKey", encSecKey)

	req, _ := http.NewRequest("POST", baseAPI+path, strings.NewReader(form.Encode()))
	req.Header.Set("Content-Type", "application/x-www-form-urlencoded")
	req.Header.Set("User-Agent", "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36")
	req.Header.Set("Referer", "https://music.163.com/")
	req.Header.Set("Origin", "https://music.163.com")
	req.Header.Set("Accept", "application/json, text/plain, */*")
	req.Header.Set("Accept-Language", "zh-CN,zh;q=0.9,en;q=0.8")
	req.Header.Set("X-Requested-With", "XMLHttpRequest")
	// 浏览器特有的 sec-* 头
	req.Header.Set("sec-ch-ua", `"Not_A Brand";v="8", "Chromium";v="120", "Google Chrome";v="120"`)
	req.Header.Set("sec-ch-ua-mobile", "?0")
	req.Header.Set("sec-ch-ua-platform", `"Windows"`)
	req.Header.Set("sec-fetch-dest", "empty")
	req.Header.Set("sec-fetch-mode", "cors")
	req.Header.Set("sec-fetch-site", "same-origin")

	resp, err := client.Do(req)
	if err != nil {
		fmt.Printf("[weapiPost] 请求失败 path=%s err=%s\n", path, err.Error())
		return nil, err
	}
	defer resp.Body.Close()
	data, err := io.ReadAll(resp.Body)
	if err != nil {
		fmt.Printf("[weapiPost] 读取响应失败 path=%s err=%s\n", path, err.Error())
		return nil, err
	}
	fmt.Printf("[weapiPost] path=%s status=%d size=%d\n", path, resp.StatusCode, len(data))
	return data, nil
}

// 简单 GET（用于不需要加密的接口）
func simpleGet(path string) ([]byte, error) {
	req, _ := http.NewRequest("GET", baseAPI+path, nil)
	req.Header.Set("User-Agent", "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36")
	req.Header.Set("Referer", "https://music.163.com/")
	req.Header.Set("Accept", "application/json, text/plain, */*")
	req.Header.Set("Accept-Language", "zh-CN,zh;q=0.9,en;q=0.8")
	resp, err := client.Do(req)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	return io.ReadAll(resp.Body)
}

// ── 处理器 ──

func handlePing(w http.ResponseWriter, r *http.Request) {
	// api 版本用于让 QML 判断后台是否还是插件升级前拉起的旧进程。
	// 旧 server 没有这个字段，QML 会重启它；改动协议时递增。
	writeJSON(w, map[string]interface{}{"code": 200, "msg": "pong", "api": 2})
}

func handleSearch(w http.ResponseWriter, r *http.Request) {
	kw := r.URL.Query().Get("keywords")
	if kw == "" {
		writeError(w, "缺少 keywords")
		return
	}
	body := fmt.Sprintf(`{"s":"%s","type":1,"limit":30,"offset":0}`, kw)
	data, err := weapiPost("/weapi/search/get", body)
	if err != nil {
		writeError(w, err.Error())
		return
	}
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.Write(data)
}

func handleSongUrl(w http.ResponseWriter, r *http.Request) {
	id := r.URL.Query().Get("id")
	if id == "" {
		writeError(w, "缺少 id")
		return
	}
	body := fmt.Sprintf(`{"ids":"[%s]","level":"standard","encodeType":"mp3"}`, id)
	data, err := weapiPost("/weapi/song/enhance/player/url/v1", body)
	if err != nil {
		writeError(w, err.Error())
		return
	}
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.Write(data)
}

func handleLyric(w http.ResponseWriter, r *http.Request) {
	id := r.URL.Query().Get("id")
	if id == "" {
		writeError(w, "缺少 id")
		return
	}
	body := fmt.Sprintf(`{"id":%s,"lv":-1,"tv":-1}`, id)
	data, err := weapiPost("/weapi/song/lyric", body)
	if err != nil {
		writeError(w, err.Error())
		return
	}
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.Write(data)
}

func handlePlaylistDetail(w http.ResponseWriter, r *http.Request) {
	id := r.URL.Query().Get("id")
	if id == "" {
		writeError(w, "缺少 id")
		return
	}
	body := fmt.Sprintf(`{"id":%s,"n":1000,"s":8}`, id)
	data, err := weapiPost("/weapi/v6/playlist/detail", body)
	if err != nil {
		writeError(w, err.Error())
		return
	}
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.Write(data)
}

func handleRecommend(w http.ResponseWriter, r *http.Request) {
	data, err := weapiPost("/weapi/v1/discovery/recommend/resource", `{"cat":"全部","limit":10,"offset":0,"total":true}`)
	if err != nil {
		writeError(w, err.Error())
		return
	}
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.Write(data)
}

func handleDailyRecommend(w http.ResponseWriter, r *http.Request) {
	data, err := weapiPost("/weapi/v2/discovery/recommend/songs", `{"limit":30,"offset":0,"total":true}`)
	if err != nil {
		writeError(w, err.Error())
		return
	}
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.Write(data)
}

func handleToplist(w http.ResponseWriter, r *http.Request) {
	data, err := simpleGet("/api/toplist")
	if err != nil {
		writeError(w, err.Error())
		return
	}
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.Write(data)
}

func handleTopListDetail(w http.ResponseWriter, r *http.Request) {
	id := r.URL.Query().Get("id")
	if id == "" {
		id = r.URL.Query().Get("idx")
	}
	if id == "" {
		writeError(w, "缺少 id")
		return
	}
	body := fmt.Sprintf(`{"id":%s,"n":1000,"s":8}`, id)
	data, err := weapiPost("/weapi/v6/playlist/detail", body)
	if err != nil {
		writeError(w, err.Error())
		return
	}
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.Write(data)
}

// 保存当前 cookies 到 cookies.json
func saveCookiesToFile() {
	exePath, err := os.Executable()
	if err != nil {
		return
	}
	cookiePath := filepath.Join(filepath.Dir(exePath), "cookies.json")
	url, _ := url.Parse("https://music.163.com")
	cookies := cookieJar.Cookies(url)
	cookieMap := make(map[string]string)
	for _, c := range cookies {
		cookieMap[c.Name] = c.Value
	}
	data, _ := json.MarshalIndent(cookieMap, "", "  ")
	os.WriteFile(cookiePath, data, 0644)
}

// 极简登录页（只需要粘贴 MUSIC_U）
func handleLoginPage(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Content-Type", "text/html; charset=utf-8")
	w.Write([]byte(`<!DOCTYPE html>
<html><head><meta charset="utf-8"><title>网易云登录</title>
<style>body{font-family:sans-serif;max-width:500px;margin:40px auto;padding:20px}
h1{font-size:20px;color:#c20c0c}.tip{color:#666;font-size:14px;line-height:1.8;margin:15px 0}
textarea{width:100%;height:80px;padding:10px;box-sizing:border-box;border:1px solid #ddd;border-radius:4px;font-family:monospace;font-size:13px}
button{padding:10px 30px;background:#c20c0c;color:white;border:none;border-radius:4px;cursor:pointer;font-size:15px}
button:hover{background:#a00a0a}#result{margin-top:15px;font-weight:bold}</style></head>
<body><h1>网易云音乐登录</h1>
<div class="tip">1. 电脑浏览器打开 <b>music.163.com</b> 并登录<br>
2. 打开浏览器的 <b>Cookie-Editor</b> 扩展<br>
3. 找到 <b>MUSIC_U</b>，复制它的值，粘贴到下面，点击导入</div>
<textarea id="musicU" placeholder="粘贴 MUSIC_U 的值（一长串字符）"></textarea>
<br><br><button onclick="doImport()">导入登录</button>
<p id="result"></p>
<script>function doImport(){var v=document.getElementById("musicU").value.trim();
if(!v){alert("请输入 MUSIC_U");return}
fetch("/cookies/import",{method:"POST",headers:{"Content-Type":"application/json"},
body:JSON.stringify({MUSIC_U:v})}).then(r=>r.json()).then(d=>{
if(d.code===200){document.getElementById("result").innerHTML='<span style="color:green">登录成功！可以关闭此页面，回到词典笔查看</span>'}
else{document.getElementById("result").innerHTML='<span style="color:red">失败: '+(d.msg||"未知错误")+'</span>'}
}).catch(e=>{document.getElementById("result").innerHTML='<span style="color:red">请求失败: '+e+'</span>'})}</script>
</body></html>`))
}

// 导入 cookies（只需要 MUSIC_U）
func handleImportCookies(w http.ResponseWriter, r *http.Request) {
	if r.Method != "POST" {
		writeError(w, "需要 POST 请求")
		return
	}
	var req map[string]string
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		writeError(w, "JSON 解析失败")
		return
	}
	musicU, ok := req["MUSIC_U"]
	if !ok || musicU == "" {
		writeError(w, "MUSIC_U 不能为空")
		return
	}
	// 设置 MUSIC_U cookie
	u, _ := url.Parse("https://music.163.com")
	cookieJar.SetCookies(u, []*http.Cookie{
		{Name: "MUSIC_U", Value: musicU, Domain: ".music.163.com", Path: "/"},
	})
	// 访问首页获取 __csrf 和 NMTID（网易云需要这些）
	client.Get("https://music.163.com")
	// 保存到文件
	saveCookiesToFile()
	fmt.Printf("[cookies] 导入 MUSIC_U 成功，已保存到 cookies.json\n")
	writeJSON(w, map[string]interface{}{"code": 200, "msg": "登录成功"})
}

func handleLoginStatus(w http.ResponseWriter, r *http.Request) {
	serveUserEndpoint(w, "login_status", func() ([]byte, error) {
		return weapiPost("/weapi/w/nuser/account/get", `{}`)
	})
}

func handleLogout(w http.ResponseWriter, r *http.Request) {
	// 无论上游是否可达，先清除本地用户缓存与离线模式，
	// 避免离线退出后下次启动又读到缓存里的旧账号
	clearUserCache()
	data, err := weapiPost("/weapi/logout", `{}`)
	if err != nil {
		// 离线退出：本地已清除，返回成功让前端清登录状态
		writeJSON(w, map[string]interface{}{"code": 200, "offline": true, "msg": "离线退出（本地已清除）"})
		return
	}
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.Write(data)
}

// 离线模式开关：GET 查询 / POST 设置（持久化到 user_cache.json）
func handleOfflineMode(w http.ResponseWriter, r *http.Request) {
	if r.Method == "POST" {
		var req struct {
			Offline bool `json:"offline"`
		}
		if json.NewDecoder(r.Body).Decode(&req) != nil {
			writeError(w, "JSON 解析失败")
			return
		}
		userCacheMu.Lock()
		offlineMode = req.Offline
		userCacheMu.Unlock()
		saveUserCache()
		fmt.Printf("[offline] 离线模式切换为: %v\n", offlineMode)
		writeJSON(w, map[string]interface{}{"code": 200, "offline": offlineMode})
		return
	}
	userCacheMu.Lock()
	off := offlineMode
	count := len(userCache)
	userCacheMu.Unlock()
	writeJSON(w, map[string]interface{}{"code": 200, "offline": off, "cachedItems": count})
}

func handleUserPlaylist(w http.ResponseWriter, r *http.Request) {
	uid := r.URL.Query().Get("uid")
	if uid == "" {
		writeError(w, "缺少 uid")
		return
	}
	serveUserEndpoint(w, "user_playlist", func() ([]byte, error) {
		body := fmt.Sprintf(`{"uid":%s,"limit":30,"offset":0,"includeVideo":true}`, uid)
		return weapiPost("/weapi/user/playlist", body)
	})
}

// ── 用户详情（等级、签名、关注/粉丝、听歌次数）──
func handleUserDetail(w http.ResponseWriter, r *http.Request) {
	uid := r.URL.Query().Get("uid")
	if uid == "" {
		writeError(w, "缺少 uid")
		return
	}
	serveUserEndpoint(w, "user_detail", func() ([]byte, error) {
		return weapiPost("/weapi/v1/user/detail/"+uid, `{}`)
	})
}

// ── 用户等级 ──
func handleUserLevel(w http.ResponseWriter, r *http.Request) {
	serveUserEndpoint(w, "user_level", func() ([]byte, error) {
		return weapiPost("/weapi/user/level", `{}`)
	})
}

// ── 用户订阅统计（歌单、歌手、专辑、MV等数量）──
func handleUserSubcount(w http.ResponseWriter, r *http.Request) {
	data, err := weapiPost("/weapi/user/subcount", `{}`)
	if err != nil {
		writeError(w, err.Error())
		return
	}
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.Write(data)
}

// ── 私人 FM ──
func handlePersonalFM(w http.ResponseWriter, r *http.Request) {
	data, err := weapiPost("/weapi/v1/radio/get", `{}`)
	if err != nil {
		writeError(w, err.Error())
		return
	}
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.Write(data)
}

// ── 最近播放记录 ──
func handleRecentSong(w http.ResponseWriter, r *http.Request) {
	limit := r.URL.Query().Get("limit")
	if limit == "" {
		limit = "100"
	}
	// 最近播放是 GET 接口，不是 weapi POST
	data, err := simpleGet("/api/record/recent/song?limit=" + limit)
	if err != nil {
		writeError(w, err.Error())
		return
	}
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.Write(data)
}

// ── 喜欢/取消喜欢音乐 ──
func handleLike(w http.ResponseWriter, r *http.Request) {
	id := r.URL.Query().Get("id")
	like := r.URL.Query().Get("like")
	if id == "" {
		writeError(w, "缺少 id")
		return
	}
	if like == "" {
		like = "true"
	}
	body := fmt.Sprintf(`{"alg":"itembased","trackId":%s,"like":%s,"time":25}`, id, like)
	data, err := weapiPost("/weapi/radio/like", body)
	if err != nil {
		writeError(w, err.Error())
		return
	}
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.Write(data)
}

// ── 每日签到（+3经验，安卓端）──
func handleDailySignin(w http.ResponseWriter, r *http.Request) {
	// type=1 安卓端（+3经验），type=0 PC端（+2经验）
	body := `{"type":1}`
	data, err := weapiPost("/weapi/point/dailyTask", body)
	if err != nil {
		writeError(w, err.Error())
		return
	}
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.Write(data)
}

// ── 提交听歌记录（+0.5经验/首，每天上限10首）──
func handleScrobble(w http.ResponseWriter, r *http.Request) {
	id := r.URL.Query().Get("id")
	sourceid := r.URL.Query().Get("sourceid")
	timeStr := r.URL.Query().Get("time")
	if id == "" {
		writeError(w, "缺少 id")
		return
	}
	if sourceid == "" {
		sourceid = "0"
	}
	if timeStr == "" {
		timeStr = "0"
	}
	// 构造听歌记录日志
	logs := fmt.Sprintf(`[{"action":"play","json":{"id":%s,"sourceId":%s,"time":%s,"download":0,"end":"ui","type":"song","wifi":0}}]`, id, sourceid, timeStr)
	body := fmt.Sprintf(`{"logs":%s}`, logs)
	data, err := weapiPost("/weapi/feedback/weblog", body)
	if err != nil {
		writeError(w, err.Error())
		return
	}
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.Write(data)
}

// ── 下载和缓存 ──

func handleCache(w http.ResponseWriter, r *http.Request) {
	id := r.URL.Query().Get("id")
	urlParam := r.URL.Query().Get("url")

	if id == "" && urlParam == "" {
		writeError(w, "缺少 id 或 url")
		return
	}

	var cacheFile string
	var songUrl string

	if urlParam != "" {
		// 直接传 URL，用哈希作为缓存文件名
		hash := md5.Sum([]byte(urlParam))
		cacheFile = filepath.Join(cacheDir, fmt.Sprintf("%x.mp3", hash))
		songUrl = urlParam
	} else {
		// 传 ID，先获取播放地址
		cacheFile = filepath.Join(cacheDir, id+".mp3")
	}

	// 检查缓存
	if _, err := os.Stat(cacheFile); err == nil {
		writeJSON(w, map[string]interface{}{"code": 200, "path": cacheFile, "cached": true})
		return
	}

	// 如果是 ID 模式，先获取播放地址
	if songUrl == "" {
		body := fmt.Sprintf(`{"ids":"[%s]","level":"standard","encodeType":"mp3"}`, id)
		data, err := weapiPost("/weapi/song/enhance/player/url/v1", body)
		if err != nil {
			writeError(w, err.Error())
			return
		}
		var result map[string]interface{}
		json.Unmarshal(data, &result)
		songs, _ := result["data"].([]interface{})
		if len(songs) == 0 {
			writeError(w, "无法获取播放地址")
			return
		}
		song := songs[0].(map[string]interface{})
		songUrl, _ = song["url"].(string)
		if songUrl == "" {
			writeError(w, "歌曲无可用播放地址（可能需要 VIP）")
			return
		}
	}

	fmt.Printf("[cache] downloading to %s\n", cacheFile)
	updateTransferStatus("cache", filepath.Base(cacheFile), 0, 0, true, "")
	if err := downloadFileWithProgress(songUrl, cacheFile, "cache"); err != nil {
		updateTransferStatus("cache", filepath.Base(cacheFile), 0, 0, false, err.Error())
		writeError(w, "下载失败: "+err.Error())
		return
	}
	updateTransferStatus("cache", filepath.Base(cacheFile), 1, 1, false, "")
	writeJSON(w, map[string]interface{}{"code": 200, "path": cacheFile, "cached": false})
}

func handleDownload(w http.ResponseWriter, r *http.Request) {
	id := r.URL.Query().Get("id")
	name := r.URL.Query().Get("name")
	artist := r.URL.Query().Get("artist")
	includeLrc := r.URL.Query().Get("downloadLrc") == "1"
	if id == "" {
		writeError(w, "缺少 id")
		return
	}
	safeName := sanitizeFilename(name)
	if safeName == "" {
		safeName = id
	}
	// 单曲统一放在 /userdisk/Music/netease 根目录（与批量下载同处一个目录），
	// 这样词典笔播放器里多首单曲属于同一个目录，可以连续播放/切换。
	targetDir := musicDir
	if err := os.MkdirAll(targetDir, 0755); err != nil {
		writeError(w, "创建目录失败: "+err.Error())
		return
	}
	dlFile := filepath.Join(targetDir, safeName+".mp3")
	if existID := readLocalSongID(dlFile); existID != "" && existID != id {
		// 同名不同曲：用「歌名 - 歌手」区分，避免互相覆盖
		alt := sanitizeFilename(name + " - " + artist)
		if alt == "" || alt == safeName {
			alt = safeName + " - " + id
		}
		dlFile = filepath.Join(targetDir, alt+".mp3")
	}
	lrcFile := strings.TrimSuffix(dlFile, filepath.Ext(dlFile)) + ".lrc"
	if _, err := os.Stat(dlFile); err == nil {
		if includeLrc {
			if err := ensureLyricFile(id, lrcFile); err != nil {
				fmt.Printf("[download] 歌词补齐失败: %v\n", err)
			}
		}
		_, lrcErr := os.Stat(lrcFile)
		writeJSON(w, map[string]interface{}{"code": 200, "path": dlFile, "lrcPath": lrcFile, "lrc": lrcErr == nil, "msg": "已存在"})
		return
	}
	body := fmt.Sprintf(`{"ids":"[%s]","level":"standard","encodeType":"mp3"}`, id)
	data, err := weapiPost("/weapi/song/enhance/player/url/v1", body)
	if err != nil {
		writeError(w, err.Error())
		return
	}
	var result map[string]interface{}
	json.Unmarshal(data, &result)
	songs, _ := result["data"].([]interface{})
	if len(songs) == 0 {
		writeError(w, "无法获取播放地址")
		return
	}
	song := songs[0].(map[string]interface{})
	songUrl, _ := song["url"].(string)
	if songUrl == "" {
		writeError(w, "歌曲无可用播放地址")
		return
	}
	updateTransferStatus("download", filepath.Base(dlFile), 0, 0, true, "")
	if err := downloadFileWithProgress(songUrl, dlFile, "download"); err != nil {
		updateTransferStatus("download", filepath.Base(dlFile), 0, 0, false, err.Error())
		writeError(w, "下载失败: "+err.Error())
		return
	}
	lrcOK := false
	if includeLrc {
		if err := downloadLyricFile(id, lrcFile); err != nil {
			fmt.Printf("[download] lyric failed: %v\n", err)
		} else {
			lrcOK = true
		}
	}
	if err := writeDownloadedSongMetadata(id, name, artist, dlFile, 0); err != nil {
		fmt.Printf("[download] metadata write failed: %v\n", err)
	}
	updateTransferStatus("download", filepath.Base(dlFile), 1, 1, false, "")
	writeJSON(w, map[string]interface{}{"code": 200, "path": dlFile, "lrcPath": lrcFile, "name": name, "artist": artist, "lrc": lrcOK})
}

// ensureLyricFile 确保同名歌词文件存在，缺失时重新拉取
func ensureLyricFile(id string, dest string) error {
	if fi, err := os.Stat(dest); err == nil && fi.Size() > 0 {
		return nil
	}
	return downloadLyricFile(id, dest)
}

func downloadLyricFile(id string, dest string) error {
	body := fmt.Sprintf(`{"id":%s,"lv":-1,"tv":-1}`, id)
	data, err := weapiPost("/weapi/song/lyric", body)
	if err != nil {
		return err
	}
	var result map[string]interface{}
	if err := json.Unmarshal(data, &result); err != nil {
		return err
	}
	lrcObj, ok := result["lrc"].(map[string]interface{})
	if !ok {
		return fmt.Errorf("未找到歌词")
	}
	lyrics, _ := lrcObj["lyric"].(string)
	if strings.TrimSpace(lyrics) == "" {
		return fmt.Errorf("歌词为空")
	}
	return os.WriteFile(dest, []byte(lyrics), 0644)
}

func handleDownloads(w http.ResponseWriter, r *http.Request) {
	var list []map[string]interface{}
	err := filepath.Walk(musicDir, func(path string, info os.FileInfo, walkErr error) error {
		if walkErr != nil || info == nil || info.IsDir() {
			return nil
		}
		if filepath.Clean(path) == filepath.Clean(cacheDir) || strings.HasPrefix(filepath.Clean(path), filepath.Clean(cacheDir)+string(os.PathSeparator)) {
			return nil
		}
		ext := strings.ToLower(filepath.Ext(info.Name()))
		if ext != ".mp3" && ext != ".flac" && ext != ".m4a" && ext != ".aac" {
			return nil
		}
		metadataPath := strings.TrimSuffix(path, filepath.Ext(path)) + ".json"
		var metadata struct {
			ID     string `json:"id"`
			Name   string `json:"name"`
			Artist string `json:"artist"`
		}
		if data, err := os.ReadFile(metadataPath); err == nil {
			json.Unmarshal(data, &metadata)
		}
		if metadata.Name == "" {
			metadata.Name = strings.TrimSuffix(info.Name(), ext)
		}
		lrcPath := strings.TrimSuffix(path, filepath.Ext(path)) + ".lrc"
		lrcOK := false
		if fi, statErr := os.Stat(lrcPath); statErr == nil && fi.Size() > 0 {
			lrcOK = true
		} else {
			lrcPath = ""
		}
		list = append(list, map[string]interface{}{
			"id":      metadata.ID,
			"name":    metadata.Name,
			"artist":  metadata.Artist,
			"path":    path,
			"size":    fmt.Sprintf("%.1fMB", float64(info.Size())/1024/1024),
			"lrc":     lrcOK,
			"lrcPath": lrcPath,
		})
		return nil
	})
	if err != nil {
		writeError(w, "扫描下载目录失败: "+err.Error())
		return
	}
	writeJSON(w, map[string]interface{}{"code": 200, "files": list})
}

// handleLocalLyric 读取本地已下载的同名歌词文件（限制在音乐目录内）
func handleLocalLyric(w http.ResponseWriter, r *http.Request) {
	p := r.URL.Query().Get("path")
	if p == "" {
		if id := r.URL.Query().Get("id"); id != "" {
			p = findDownloadedLrcByID(id)
		}
	}
	if p == "" {
		writeError(w, "未找到本地歌词")
		return
	}
	cleanPath := filepath.Clean(p)
	cleanRoot := filepath.Clean(musicDir)
	if cleanPath != cleanRoot && !strings.HasPrefix(cleanPath, cleanRoot+string(os.PathSeparator)) {
		writeError(w, "路径不合法")
		return
	}
	data, err := os.ReadFile(cleanPath)
	if err != nil {
		writeError(w, "读取歌词失败: "+err.Error())
		return
	}
	writeJSON(w, map[string]interface{}{"code": 200, "lyric": string(data), "path": cleanPath})
}

// findDownloadedLrcByID 通过歌曲 id 在下载目录中查找同名歌词文件
func findDownloadedLrcByID(id string) string {
	found := ""
	filepath.Walk(musicDir, func(path string, info os.FileInfo, err error) error {
		if err != nil || info == nil || info.IsDir() || found != "" {
			return nil
		}
		if filepath.Clean(path) == filepath.Clean(cacheDir) || strings.HasPrefix(filepath.Clean(path), filepath.Clean(cacheDir)+string(os.PathSeparator)) {
			return nil
		}
		if strings.ToLower(filepath.Ext(info.Name())) != ".json" {
			return nil
		}
		data, readErr := os.ReadFile(path)
		if readErr != nil {
			return nil
		}
		var meta struct {
			ID string `json:"id"`
		}
		if json.Unmarshal(data, &meta) != nil || meta.ID == "" || meta.ID != id {
			return nil
		}
		lrc := strings.TrimSuffix(path, ".json") + ".lrc"
		if fi, statErr := os.Stat(lrc); statErr == nil && fi.Size() > 0 {
			found = lrc
		}
		return nil
	})
	return found
}

// ── 批量下载 API ──
func handleBatchStart(w http.ResponseWriter, r *http.Request) {
	if r.Method != "POST" {
		writeError(w, "需要 POST")
		return
	}
	var req struct {
		Songs []BatchTask `json:"songs"`
	}
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		writeError(w, "JSON 解析失败: "+err.Error())
		return
	}
	if len(req.Songs) == 0 {
		writeError(w, "歌曲列表为空")
		return
	}
	startBatchDownload(req.Songs)
	writeJSON(w, map[string]interface{}{"code": 200, "msg": "已开始批量下载", "total": len(req.Songs)})
}

func handleBatchStatus(w http.ResponseWriter, r *http.Request) {
	status := getBatchStatus()
	writeJSON(w, map[string]interface{}{"code": 200, "status": status})
}

func handleBatchCancel(w http.ResponseWriter, r *http.Request) {
	cancelBatchDownload()
	writeJSON(w, map[string]interface{}{"code": 200, "msg": "已取消"})
}

func handleTransferStatus(w http.ResponseWriter, r *http.Request) {
	status := getTransferStatus()
	writeJSON(w, map[string]interface{}{"code": 200, "status": status})
}

// ── 本地音乐管理 API ──
func handleLocalList(w http.ResponseWriter, r *http.Request) {
	var list []map[string]interface{}
	// 扫描 /userdisk/Music/ 下所有音乐文件（包括子目录）
	filepath.Walk(localMusicRoot, func(path string, info os.FileInfo, err error) error {
		if err != nil || info.IsDir() {
			return nil
		}
		ext := strings.ToLower(filepath.Ext(path))
		if ext == ".mp3" || ext == ".flac" || ext == ".m4a" || ext == ".aac" || ext == ".wav" || ext == ".ogg" {
			// 跳过缓存目录
			if strings.Contains(path, "/cache/") {
				return nil
			}
			lrcPath := strings.TrimSuffix(path, filepath.Ext(path)) + ".lrc"
			lrcOK := false
			if fi, statErr := os.Stat(lrcPath); statErr == nil && fi.Size() > 0 {
				lrcOK = true
			} else {
				lrcPath = ""
			}
			// 读取下载时写入的元数据（歌单内顺序、歌手）
			var metadata struct {
				Artist string `json:"artist"`
				Index  int    `json:"index"`
			}
			if data, readErr := os.ReadFile(strings.TrimSuffix(path, filepath.Ext(path)) + ".json"); readErr == nil {
				json.Unmarshal(data, &metadata)
			}
			// 所属目录（相对 /userdisk/Music），本地音乐页按它分组显示歌单
			folder, relErr := filepath.Rel(localMusicRoot, filepath.Dir(path))
			if relErr != nil || folder == "." {
				folder = ""
			}
			folder = filepath.ToSlash(folder)
			list = append(list, map[string]interface{}{
				"name":    strings.TrimSuffix(info.Name(), ext),
				"path":    path,
				"size":    info.Size(),
				"sizeStr": fmt.Sprintf("%.1fMB", float64(info.Size())/1024/1024),
				"modTime": info.ModTime().Unix(),
				"ext":     ext,
				"lrc":     lrcOK,
				"lrcPath": lrcPath,
				"artist":  metadata.Artist,
				"index":   metadata.Index,
				"folder":  folder,
			})
		}
		return nil
	})
	if list == nil {
		list = []map[string]interface{}{}
	}
	writeJSON(w, map[string]interface{}{"code": 200, "files": list, "count": len(list)})
}

func handleLocalDelete(w http.ResponseWriter, r *http.Request) {
	if r.Method != "POST" {
		writeError(w, "需要 POST")
		return
	}
	var req struct {
		Path string `json:"path"`
	}
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		writeError(w, "JSON 解析失败")
		return
	}
	if req.Path == "" {
		writeError(w, "缺少 path")
		return
	}
	// 安全检查：只允许删除 /userdisk/Music/ 下的文件
	if !strings.HasPrefix(req.Path, localMusicRoot) {
		writeError(w, "路径不合法")
		return
	}
	if err := os.Remove(req.Path); err != nil {
		writeError(w, "删除失败: "+err.Error())
		return
	}
	writeJSON(w, map[string]interface{}{"code": 200, "msg": "已删除"})
}

// 下载文件
func downloadFile(url, dest string) error {
	return downloadFileWithProgress(url, dest, "download")
}

func downloadFileWithProgress(url, dest, action string) error {
	dir := filepath.Dir(dest)
	if err := os.MkdirAll(dir, 0755); err != nil {
		return err
	}
	req, err := http.NewRequest("GET", url, nil)
	if err != nil {
		return err
	}
	req.Header.Set("User-Agent", "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36")
	req.Header.Set("Referer", "https://music.163.com/")
	req.Header.Set("Accept", "*/*")
	resp, err := client.Do(req)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	fmt.Printf("[download] status=%d content-type=%s content-length=%s\n",
		resp.StatusCode, resp.Header.Get("Content-Type"), resp.Header.Get("Content-Length"))
	if resp.StatusCode != 200 {
		return fmt.Errorf("HTTP %d", resp.StatusCode)
	}
	// 先写临时文件，成功后再 rename。
	// 直接写目标文件的旧实现会在断网/取消时留下半截 .mp3，
	// 下次 /download 看到文件已存在就直接返回成功，歌曲永久损坏。
	out, err := os.CreateTemp(dir, ".part-*")
	if err != nil {
		return err
	}
	tmpName := out.Name()
	committed := false
	defer func() {
		out.Close()
		if !committed {
			os.Remove(tmpName)
		}
	}()

	total := resp.ContentLength
	if total <= 0 {
		total = 0
	}
	updatedName := filepath.Base(dest)
	updateTransferStatus(action, updatedName, total, 0, true, "")
	buf := make([]byte, 64*1024)
	written := int64(0)
	for {
		n, readErr := resp.Body.Read(buf)
		if n > 0 {
			if _, wErr := out.Write(buf[:n]); wErr != nil {
				updateTransferStatus(action, updatedName, total, written, false, wErr.Error())
				return wErr
			}
			written += int64(n)
			if total > 0 {
				updateTransferStatus(action, updatedName, total, written, true, "")
			}
		}
		if readErr == io.EOF {
			break
		}
		if readErr != nil {
			updateTransferStatus(action, updatedName, total, written, false, readErr.Error())
			return readErr
		}
	}
	if err := out.Sync(); err != nil {
		return err
	}
	if err := out.Close(); err != nil {
		return err
	}
	// CreateTemp 默认 0600；音乐文件给 0644，方便其它进程（文件管理器/播放器）读取。
	if err := os.Chmod(tmpName, 0644); err != nil {
		return err
	}
	if err := os.Rename(tmpName, dest); err != nil {
		return err
	}
	committed = true
	if total > 0 {
		updateTransferStatus(action, updatedName, total, total, false, "")
	} else {
		updateTransferStatus(action, updatedName, written, written, false, "")
	}
	fmt.Printf("[download] saved %d bytes to %s\n", written, dest)
	return nil
}

// 清理文件名中的非法字符
// 清理超过 7 天的缓存文件，避免缓存目录无限增长
func cleanOldCache() {
	files, err := os.ReadDir(cacheDir)
	if err != nil {
		return
	}
	now := time.Now()
	cleaned := 0
	for _, f := range files {
		if f.IsDir() {
			continue
		}
		info, err := f.Info()
		if err != nil {
			continue
		}
		if now.Sub(info.ModTime()) > 7*24*time.Hour {
			os.Remove(filepath.Join(cacheDir, f.Name()))
			cleaned++
		}
	}
	if cleaned > 0 {
		fmt.Printf("[cache] 清理了 %d 个过期缓存文件\n", cleaned)
	}
}

func sanitizeFilename(name string) string {
	replacer := strings.NewReplacer("/", "_", "\\", "_", ":", "_", "*", "_", "?", "_", "\"", "_", "<", "_", ">", "_", "|", "_")
	return strings.TrimSpace(replacer.Replace(name))
}

// ── 搜索历史持久化 ──
// 保存到本地 JSON 文件，重启后不丢失

func loadSearchHistory() []string {
	data, err := os.ReadFile(searchHistoryFile)
	if err != nil {
		return []string{}
	}
	var list []string
	if err := json.Unmarshal(data, &list); err != nil {
		return []string{}
	}
	return list
}

func saveSearchHistory(list []string) {
	os.MkdirAll(filepath.Dir(searchHistoryFile), 0755)
	data, _ := json.Marshal(list)
	os.WriteFile(searchHistoryFile, data, 0644)
}

func handleSearchHistory(w http.ResponseWriter, r *http.Request) {
	switch r.Method {
	case "GET":
		list := loadSearchHistory()
		writeJSON(w, map[string]interface{}{"code": 200, "history": list})
	case "POST":
		var req struct {
			Keyword string `json:"keyword"`
		}
		if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
			writeError(w, "JSON 解析失败")
			return
		}
		kw := strings.TrimSpace(req.Keyword)
		if kw == "" {
			writeError(w, "关键词为空")
			return
		}
		list := loadSearchHistory()
		newList := []string{kw}
		for _, item := range list {
			if item != kw {
				newList = append(newList, item)
			}
		}
		if len(newList) > 20 {
			newList = newList[:20]
		}
		saveSearchHistory(newList)
		writeJSON(w, map[string]interface{}{"code": 200, "history": newList})
	case "DELETE":
		saveSearchHistory([]string{})
		writeJSON(w, map[string]interface{}{"code": 200, "msg": "已清除"})
	default:
		writeError(w, "不支持的方法")
	}
}

// 音频流代理：C++ 播放器从本地 127.0.0.1:8002/audio?url=xxx 读取，Go 转发到网易云 CDN
// 音频流代理
func handleAudioProxy(w http.ResponseWriter, r *http.Request) {
	audioUrl := r.URL.Query().Get("url")
	if audioUrl == "" {
		http.Error(w, "missing url", 400)
		return
	}
	fmt.Printf("[audio-proxy] proxying: %s\n", audioUrl[:min(80, len(audioUrl))])

	req, err := http.NewRequest("GET", audioUrl, nil)
	if err != nil {
		http.Error(w, "create request failed: "+err.Error(), 500)
		return
	}
	// 设置请求头
	req.Header.Set("User-Agent", "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36")
	req.Header.Set("Referer", "https://music.163.com/")
	req.Header.Set("Accept", "*/*")
	// 注意：不透传 Range 请求，总是返回完整文件（200）
	// FFmpeg 的 avformat_open_input() 对 206 分块响应支持不好，会报 Invalid data
	// 跳转播放时 FFmpeg 会重新发 Range，但初始打开必须是完整文件

	resp, err := client.Do(req)
	if err != nil {
		fmt.Printf("[audio-proxy] request failed: %v\n", err)
		http.Error(w, "upstream failed: "+err.Error(), 502)
		return
	}
	defer resp.Body.Close()

	fmt.Printf("[audio-proxy] upstream status: %d, content-type: %s, content-length: %s\n",
		resp.StatusCode, resp.Header.Get("Content-Type"), resp.Header.Get("Content-Length"))

	// 只透传安全的响应头，不透传 Content-Encoding（避免 FFmpeg 不支持的压缩）
	w.Header().Set("Content-Type", resp.Header.Get("Content-Type"))
	if cl := resp.Header.Get("Content-Length"); cl != "" {
		w.Header().Set("Content-Length", cl)
	}
	w.Header().Set("Accept-Ranges", "bytes")
	// 强制返回 200（即使上游返回 206），确保 FFmpeg 拿到完整文件
	w.WriteHeader(200)

	// 流式转发音频数据
	written, err := io.Copy(w, resp.Body)
	if err != nil {
		fmt.Printf("[audio-proxy] copy error after %d bytes: %v\n", written, err)
	} else {
		fmt.Printf("[audio-proxy] done, %d bytes\n", written)
	}
}

// 独立登录服务：监听 0.0.0.0:8667，只提供登录页和 cookies 导入
// 主 server 保持 127.0.0.1 更安全，登录服务单独暴露给外部浏览器
func startLoginServer() {
	mux := http.NewServeMux()
	mux.HandleFunc("/login", handleLoginPage)
	mux.HandleFunc("/verify.html", handleLoginPage)
	mux.HandleFunc("/", handleLoginPage)
	mux.HandleFunc("/cookies/import", handleImportCookies)
	fmt.Println("[web-login] 登录服务监听于 http://0.0.0.0:8667/verify.html")
	if err := http.ListenAndServe("0.0.0.0:8667", mux); err != nil {
		fmt.Println("[web-login] 登录服务停止:", err)
	}
}
