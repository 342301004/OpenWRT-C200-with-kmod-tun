'use strict';
'require view';
'require rpc';
'require ui';
'require poll';

function api(method) {
    return rpc.declare({object: 'c200ota', method: method, params: method === 'apply' ? ['run'] : [], reject: true});
}
return view.extend({
    handleSaveApply: null, handleSave: null, handleReset: null,
    render: function() {
        const base = 'https://github.com/342301004/OpenWRT-C200-with-kmod-tun/releases';
        const info = E('p'), status = E('p'), policy = E('p'), buttons = E('div');
        function update() {
            return api('status')().then(function(s) {
                info.textContent = '当前固件  ' + s.current;
                status.textContent = s.signed ? s.message : '缺少公钥，请先手动安装已签名的 OTA 固件。';
                policy.textContent = s.mode === 'auto' ? '每天 04:17 检查并自动安装（设备本地时间）' : '每天 04:17 检查，手动确认安装（设备本地时间）';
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
                button('检查更新', 'check');
                button('下载并校验', 'prepare');
                if (s.ready) button('保留配置并升级', 'apply', '确认安装版本 ' + s.ready + '？设备将重启。请先下载独立备份，升级期间不要断电。');
                if (s.mode === 'auto') button('改为手动确认', 'manual');
                else button('启用自动安装', 'auto', '今后凌晨有已签名新版时将自动刷写并重启，网络会中断。没有自动回滚，确认启用？');
            });
        }
        poll.add(update, 5);
        return update().then(function() {
            return E('div', {}, [
                E('h2', {}, 'C-200 在线升级'), info, policy, E('strong', {}, '更新状态'), status, buttons,
                E('p', {}, '仅支持保留配置升级。设备内备份不能替代离线备份。'),
                E('a', {href: L.url('admin/system/flash')}, '备份配置 / 手动刷写'), ' · ',
                E('a', {href: base, target: '_blank', rel: 'noopener noreferrer'}, '更新记录与历史固件')
            ]);
        });
    }
});
