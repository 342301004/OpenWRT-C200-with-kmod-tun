'use strict';
'require view';
'require rpc';
'require ui';
'require poll';

function api(method) {
    return rpc.declare({object: 'c200ota', method: method, params: method === 'apply' ? ['run'] : method === 'schedule' ? ['time'] : [], reject: true});
}
const chinese = /^zh/i.test(document.documentElement.lang || L.env.lang || '');
const tr = (en, zh) => chinese ? zh : en;

// The OTA client writes status messages independently of the browser session.
const messages = {
    '尚未检查': 'No checks yet.',
    '签名无效，已停止': 'Invalid signature. Update stopped.',
    '清单格式错误': 'Invalid manifest format.',
    '机型或清单错误': 'Wrong device or invalid manifest.',
    '拒绝降级': 'Downgrade blocked.',
    '当前已是最新版本': 'Firmware is up to date.',
    '正在检查签名版本': 'Checking for signed updates…',
    '无法获取发布信息，请检查网络和系统时间': 'Cannot fetch release details. Check connectivity and the system clock.',
    '无法获取 Beta 版，请确认已发布并检查网络': 'Beta release unavailable. Check publication and connectivity.',
    '固件 SHA-256 校验失败': 'Firmware SHA-256 verification failed.',
    'OpenWrt 兼容性校验失败，禁止强刷': 'OpenWrt compatibility check failed. Do not force the upgrade.',
    '临时空间不足 96 MiB': 'More than 96 MiB of temporary space is required.',
    '固件下载失败': 'Firmware download failed.',
    '待安装版本已变化，请重新下载': 'The pending version changed. Download it again.',
    '确认的版本不一致': 'The version does not match your confirmation.',
    '正在备份配置': 'Backing up settings…',
    '备份校验失败，已取消升级': 'Backup verification failed. Upgrade cancelled.',
    '正在保留配置升级，请勿断电': 'Upgrading and keeping settings. Do not disconnect power.',
    '升级启动失败': 'Could not start the upgrade.',
    '仅支持 Arista C-200': 'Only Arista C-200 is supported.',
    '未内置验证公钥，请手动安装已签名版本': 'No verification key. Install a signed release manually.'
};
function localize(message) {
    if (chinese) return message;
    return messages[message] || message
        .replace(/^发现 Build /, 'Available build ')
        .replace(/^正在下载 Build (\d+) 并校验$/, 'Downloading and verifying build $1…')
        .replace(/ 已通过签名、哈希和兼容性检查$/, ' passed signature, checksum and compatibility checks.');
}

return view.extend({
    handleSaveApply: null, handleSave: null, handleReset: null,
    render: function() {
        const base = 'https://github.com/342301004/OpenWRT-C200-with-kmod-tun/releases';
        const info = E('p'), status = E('p'), policy = E('p'), buttons = E('div');
        const channel = E('select', {id: 'ota-channel'}, [
            E('option', {value: 'stable'}, tr('Stable (main)', '正式版（main）')),
            E('option', {value: 'test'}, tr('Beta', 'Beta（测试版）'))
        ]);
        const note = E('p');
        channel.onchange = function() {
            const next = channel.value;
            if (!window.confirm(tr('Switch channel? This clears any pending download and sets installation to manual. Installed firmware will stay unchanged. Beta builds may be unstable. OTA cannot downgrade.',
                '切换通道将清除待安装的固件，改为手动安装。当前固件保持不变。Beta 版可能不稳定，OTA 不支持降级。'))) {
                channel.value = next === 'test' ? 'stable' : 'test';
                return;
            }
            saving = channel.disabled = save.disabled = true;
            buttons.replaceChildren();
            generation++;
            return api(next)().catch(function(e) {
                ui.addNotification(null, E('p', {}, e.message));
            }).finally(function() {
                generation++;
                saving = false;
                return update();
            });
        };
        const appStatus = E('p', {role: 'status'});
        const appButton = E('button', {type: 'button', class: 'btn cbi-button cbi-button-action'},
            tr('Update apps', '一键更新软件'));
        const appMessages = {
            idle: tr('No checks yet.', '尚未检查'),
            checking: tr('Refreshing package lists and checking dependencies…', '正在刷新软件源并检查依赖…'),
            installing: tr('Installing…', '正在安装…'),
            done: tr('Packages updated.', '软件包已更新。'),
            current: tr('No supported updates in configured feeds.', '当前软件源中没有可用的应用更新。'),
            feeds: tr('Package list refresh failed.', '软件源刷新失败。'),
            blocked: tr('Upgrade plan blocked. Use firmware OTA.', '升级计划超出允许范围或依赖异常，请使用固件 OTA。'),
            space: tr('At least 64 MiB of free overlay space required.', '可写分区剩余空间需至少 64 MiB。'),
            unsupported: tr('Unsupported apk version.', '当前 apk 版本不支持此操作。'),
            failed: tr('Update incomplete. Check /tmp/c200-ota/apps.log.', '更新未完成，请查看 /tmp/c200-ota/apps.log。')
        };
        appButton.onclick = function() {
            if (!window.confirm(tr('Update installed apps now? DNS, Tailscale and terminal access may disconnect. Use a local connection and keep a backup.',
                '立即更新已安装的应用？DNS、Tailscale 和终端可能中断，建议在本地网络操作并提前备份。'))) return;
            appButton.disabled = true;
            appStatus.textContent = appMessages.checking;
            return api('apps')().then(function() { window.setTimeout(update, 900); })
                .catch(function(e) { ui.addNotification(null, E('p', {}, e.message)); return update(); });
        };
        const time = E('input', {type: 'time', id: 'ota-time', step: '60', required: 'required'});
        const save = E('button', {type: 'button', class: 'btn cbi-button cbi-button-action'},
            tr('Save time', '保存时间'));
        const feedback = E('span', {role: 'status'});
        const schedule = E('p', {}, [
            E('label', {for: 'ota-time'}, tr('Daily check time', '每日检查时间')), ' ', time, ' ', save, ' ', feedback
        ]);
        let dirty = false, saving = false, busy = false, generation = 0;
        time.oninput = function() {
            dirty = true;
            feedback.textContent = '';
        };
        save.onclick = function() {
            if (saving || busy || !time.reportValidity()) return;
            saving = channel.disabled = time.disabled = save.disabled = true;
            generation++;
            feedback.textContent = tr('Saving…', '保存中…');
            return api('schedule')(time.value).then(function() {
                dirty = false;
                feedback.textContent = tr('Saved', '已保存');
            }, function() {
                feedback.textContent = tr('Could not save. Try again.', '保存失败，请重试。');
            }).finally(function() {
                generation++;
                saving = time.disabled = false;
                save.disabled = busy;
                return update();
            });
        };
        function update() {
            const request = generation;
            return api('status')().then(function(s) {
                if (request !== generation || saving) return;
                busy = !!s.busy;
                save.disabled = busy;
                appButton.disabled = busy || !s.signed;
                appStatus.textContent = (appMessages[s.apps] || appMessages.idle) + (s.packages ? ' ' + s.packages : '');
                if (!dirty && document.activeElement !== time) time.value = s.time;
                const testing = s.channel === 'test';
                channel.value = s.channel;
                channel.disabled = busy;
                note.textContent = testing ? tr('Beta builds require manual confirmation. Returning to Stable waits for a newer stable build.', 'Beta 版仅手动安装。切回正式版后，需要等待更新的正式固件。') : '';
                info.textContent = tr('Current firmware  ', '当前固件  ') + s.current +
                    (s.installed === 'test' ? tr(' (Beta)', '（Beta 版）') : tr(' (stable)', '（正式版）'));
                status.textContent = s.signed ? localize(s.message) : localize('未内置验证公钥，请手动安装已签名版本');
                policy.textContent = (!testing && s.mode === 'auto'
                    ? tr('Check and install automatically at %s daily (device time).', '每天 %s 检查并自动安装（设备本地时间）')
                    : tr('Check daily at %s (device time). Installation requires confirmation.', '每天 %s 检查，手动确认安装（设备本地时间）')
                ).replace('%s', s.time);
                buttons.replaceChildren();
                function button(label, action, warning) {
                    const b = E('button', {class: 'btn cbi-button cbi-button-action', style: 'margin:0.25em'}, label);
                    b.disabled = s.busy || !s.signed;
                    b.onclick = function() {
                        if (warning && !window.confirm(warning)) return;
                        b.disabled = true;
                        api(action)(s.ready).then(function() { window.setTimeout(update, 900); })
                            .catch(function(e) { ui.addNotification(null, E('p', {}, e.message)); });
                    };
                    buttons.appendChild(b);
                }
                button(tr('Check for updates', '检查更新'), 'check');
                button(tr('Download and verify', '下载并校验'), 'prepare');
                if (s.ready) button(tr('Upgrade and keep settings', '保留配置并升级'), 'apply', tr('Install version ', '确认安装版本 ') + s.ready + tr('? The device will restart. Save a separate backup first and keep the device powered on.', '？设备将重启。请先下载独立备份，升级期间不要断电。'));
                if (testing) return;
                if (s.mode === 'auto') button(tr('Require manual confirmation', '改为手动确认'), 'manual');
                else button(tr('Enable automatic installation', '启用自动安装'), 'auto', tr('New signed releases will install automatically during the daily check. The device will restart and interrupt network access. There is no automatic rollback. Continue?', '今后定时检查发现已签名新版时将自动刷写并重启，网络会中断。没有自动回滚，确认启用？'));
            });
        }
        poll.add(update, 5);
        return update().then(function() {
            return E('div', {}, [
                E('h2', {}, tr('C-200 OTA', 'C-200 在线升级')), info,
                E('p', {}, [E('label', {for: 'ota-channel'}, tr('Update channel', '更新通道')), ' ', channel]),
                note, policy, schedule, E('strong', {}, tr('Update status', '更新状态')), status, buttons,
                E('p', {}, tr('OTA upgrades keep settings. Keep a separate backup off the device.', '仅支持保留配置升级。设备内备份不能替代离线备份。')),
                E('a', {href: L.url('admin/system/flash')}, tr('Back up settings / Flash manually', '备份配置 / 手动刷写')), ' · ',
                E('a', {href: base, target: '_blank', rel: 'noopener noreferrer'}, tr('Release notes and previous firmware', '更新记录与历史固件')),
                E('h3', {}, tr('App updates', '软件更新')),
                E('p', {}, tr('Tailscale, AdGuard Home, ttyd and their LuCI plugins. Manual only. Firmware OTA may replace app versions.',
                    '更新 Tailscale、AdGuard Home、ttyd 及相关管理插件。仅手动触发，固件升级可能覆盖软件版本。')),
                appButton, appStatus
            ]);
        });
    }
});
