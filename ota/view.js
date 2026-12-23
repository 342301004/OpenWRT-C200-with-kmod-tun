'use strict';
'require view';
'require rpc';
'require ui';
'require poll';

function api(method) {
    return rpc.declare({object: 'c200ota', method: method, params: method === 'apply' ? ['run'] : [], reject: true});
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
        function update() {
            return api('status')().then(function(s) {
                info.textContent = tr('Current firmware  ', '当前固件  ') + s.current;
                status.textContent = s.signed ? localize(s.message) : tr('No verification key. Install a signed OTA release manually.', '缺少公钥，请先手动安装已签名的 OTA 固件。');
                policy.textContent = s.mode === 'auto' ? tr('Check and install automatically at 04:30 daily (device time).', '每天 04:30 检查并自动安装（设备本地时间）') : tr('Check daily at 04:30 (device time). Installation requires confirmation.', '每天 04:30 检查，手动确认安装（设备本地时间）');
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
                if (s.mode === 'auto') button(tr('Require manual confirmation', '改为手动确认'), 'manual');
                else button(tr('Enable automatic installation', '启用自动安装'), 'auto', tr('New signed releases will install automatically during the daily check. The device will restart and interrupt network access. There is no automatic rollback. Continue?', '今后凌晨有已签名新版时将自动刷写并重启，网络会中断。没有自动回滚，确认启用？'));
            });
        }
        poll.add(update, 5);
        return update().then(function() {
            return E('div', {}, [
                E('h2', {}, tr('C-200 OTA', 'C-200 在线升级')), info, policy, E('strong', {}, tr('Update status', '更新状态')), status, buttons,
                E('p', {}, tr('OTA upgrades keep settings. Keep a separate backup off the device.', '仅支持保留配置升级。设备内备份不能替代离线备份。')),
                E('a', {href: L.url('admin/system/flash')}, tr('Back up settings / Flash manually', '备份配置 / 手动刷写')), ' · ',
                E('a', {href: base, target: '_blank', rel: 'noopener noreferrer'}, tr('Release notes and previous firmware', '更新记录与历史固件'))
            ]);
        });
    }
});
