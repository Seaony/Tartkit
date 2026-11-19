// Copyright (c) 2026 Kubai087. Licensed under the Kubai Icons License; see LICENSE.
const OL = 'class="ol" data-t="stroke:#5393FF"';
const DEEP = 'data-t="fill:#2F6FE0"';
const DEEPS = 'data-t="stroke:#2F6FE0"';

function staticIcon(name, svg) {
  return { name, svg, target: () => ({}), draw() {} };
}

function systemMonitor(name, mark) {
  return staticIcon(name, (u) => {
    const stand = rp([[13.2,18],[17.8,18],[17.8,21.4],[21.5,21.4],[21.5,23.6],[9.5,23.6],[9.5,21.4],[13.2,21.4]], 0.8);
    const back = rr(4, 2, 23, 17.5, KR);
    const screen = rr(4, 4.6, 23, 15.3, 1.9);
    return `
      <g filter="${u.sh}"><path d="${stand}" fill="${u.loS}"/><path d="${back}" fill="${u.loS}"/></g>
      <path d="${stand}" ${OL}/>
      <path d="${back}" fill="${u.loS}"/><path d="${back}" ${OL}/>
      <g filter="${u.hi}"><path d="${screen}" fill="${u.upS}"/></g>
      <path d="${screen}" ${OL}/>
      <g transform="translate(15.5 12.8) scale(1.1) translate(-15.5 -12.8)">${mark}</g>`;
  });
}

const ICONS = [
  // macOS 开始
  systemMonitor('macos27', `
    <path d="M6.9 13Q9 12 10 9.2Q15.5 15.8 21 9.2Q22 12 24.1 13M6.9 15.7H24.1M10 7.7V17.5M21 7.7V17.5"
      fill="none" ${DEEPS} stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round"/>`),
  systemMonitor('macos26', `
    <path d="M7.5 13.4L12.6 7.2Q13 6.7 13.4 7.2L16.1 10.6L18.6 8.4Q19 8 19.4 8.5L23.6 13.4Q24 14 23.2 14H7.9Q7.1 14 7.5 13.4Z
      M10.9 11.2L12.9 8.8L15 11.4L13.3 10.8L12.3 11.9Z" fill-rule="evenodd" ${DEEP}/>
    <path d="M8.7 17.1H22.3" fill="none" ${DEEPS} stroke-width="1.6" stroke-linecap="round"/>`),
  systemMonitor('macos15', `
    <path d="M15.5 6.5Q15.9 6.5 16.1 7.1L18.8 10.5Q19.2 11.1 18.5 11.2H17.9L20.3 13.6Q20.8 14.2 20 14.4H19.5L21.7 16.1Q22.4 16.8 21.5 17H17V18.5H14V17H9.5Q8.6 16.8 9.3 16.1L11.5 14.4H11Q10.2 14.2 10.7 13.6L13.1 11.2H12.5Q11.8 11.1 12.2 10.5L14.9 7.1Q15.1 6.5 15.5 6.5Z" ${DEEP}/>`),
  systemMonitor('macos14', `
    <path d="M15.4 9.8Q15.6 6.6 19.9 6.8Q19.1 10 15.4 9.8Z" ${DEEP}/>
    <circle cx="11.3" cy="11.1" r="1.85" ${DEEP}/>
    <circle cx="15.5" cy="11.8" r="1.85" ${DEEP}/>
    <circle cx="19.7" cy="11.1" r="1.85" ${DEEP}/>
    <circle cx="13.4" cy="14.6" r="1.75" ${DEEP}/>
    <circle cx="17.6" cy="14.6" r="1.75" ${DEEP}/>
    <circle cx="15.5" cy="17.3" r="1.5" ${DEEP}/>`),
  systemMonitor('macos13', `
    <path d="M11 12.7V12.3A4.5 4.5 0 0 1 20 12.3V12.7Z" ${DEEP}/>
    <path d="M7.8 15H23.2" fill="none" ${DEEPS} stroke-width="1.6" stroke-linecap="round"/>
    <path d="M7.9 15C11.8 15 12.5 15.2 15.7 17.5L17.5 18.4H8.5Q7.9 18.4 7.9 17.8Z" ${DEEP}/>
    <path d="M19.3 18H22.6" fill="none" ${DEEPS} stroke-width="1.6" stroke-linecap="round"/>`),
  systemMonitor('macos12', `
    <path d="M7.5 16.3C10.9 16.3 11.4 13.6 13.6 10.8C16.4 7.2 20.8 7.5 23.5 10.5C20.1 9.7 18.1 11.5 18.3 13.7C18.5 15.8 21 16.6 23.6 15.6V17.9Q23.6 18.5 23 18.5H8.1Q7.5 18.5 7.5 17.9Z" ${DEEP}/>`),
  systemMonitor('macos', `
    <path d="${rr(8.8, 7.5, 13.4, 8.1, 1.3)}${rr(10.6, 9.2, 9.8, 4.5, 0.5)}" fill-rule="evenodd" ${DEEP}/>
    <path d="M15.5 15.1V17.7M11.7 18H19.3" fill="none" ${DEEPS} stroke-width="1.6" stroke-linecap="round"/>`),
  // macOS 结束
  // Linux 开始
  systemMonitor('linux', `
    <path d="M15.5 6.55C17.65 6.55 19.25 7.9 19.25 10.2V10.75
      C20.2 11.6 21.05 12.7 21.7 14.2C22.3 15.65 20.6 16.25 19.65 14.95
      C19.6 15.58 19.4 16.1 19.05 16.55C20.15 16.9 20.48 18.2 19.25 18.55H17.16
      C16.65 18.55 16.23 18.25 16 17.9H15C14.77 18.25 14.35 18.55 13.84 18.55H11.75
      C10.52 18.2 10.85 16.9 11.95 16.55C11.6 16.1 11.4 15.58 11.35 14.95
      C10.4 16.25 8.7 15.65 9.3 14.2C9.95 12.7 10.8 11.6 11.75 10.75V10.2
      C11.75 7.9 13.35 6.55 15.5 6.55Z
      M13.9 10.12Q15.5 8.58 17.1 10.12Q15.5 11.8 13.9 10.12Z
      M15.5 11.9C13.9 11.9 13 13.13 13 14.6C13 15.92 14 16.58 15.5 16.58
      C17 16.58 18 15.92 18 14.6C18 13.13 17.1 11.9 15.5 11.9Z" fill-rule="evenodd" ${DEEP}/>`),
  systemMonitor('ubuntu', `
    <path d="M10.75 10.54A5.2 5.2 0 0 1 15.6 7.45M19.86 9.81A5.2 5.2 0 0 1 19.93 15.38M15.44 17.85A5.2 5.2 0 0 1 10.92 15.1"
      fill="none" ${DEEPS} stroke-width="1.6"/>
    <circle cx="10.7" cy="12.83" r="1.55" ${DEEP}/>
    <circle cx="17.78" cy="8.28" r="1.55" ${DEEP}/>
    <circle cx="17.73" cy="16.98" r="1.55" ${DEEP}/>`),
  systemMonitor('debian', `
    <path d="M16.5 18.8C12.7 18.7 9.75 16.04 9.75 12.88C9.75 9.18 12.52 6.66 15.91 6.66C19.02 6.66 21.38 8.62 21.38 11.65C21.38 14.2 19.36 16.29 16.8 16.29C14.47 16.29 13.05 14.89 13.16 13.13C13.27 11.11 15.6 9.82 17.38 10.98C15.84 10.79 14.48 11.8 14.51 13.11C14.54 14.14 15.41 14.92 16.64 14.86C18.25 14.78 19.58 13.52 19.58 11.79C19.58 9.79 17.93 8.55 15.77 8.64C13.22 8.75 11.47 10.58 11.47 13.09C11.47 15.55 13.2 17.55 16.5 18.8Z" ${DEEP}/>`),
  systemMonitor('fedora', `
    <path d="M15.45 6.6C18.95 6.6 21.65 9.21 21.65 12.55C21.65 16 18.98 18.65 15.45 18.65H10.73Q9.35 18.65 9.35 17.27V12.55C9.35 9.23 12.04 6.6 15.45 6.6Z
      M14.04 11.9H13.64C12.17 11.9 11.1 13.01 11.1 14.48C11.1 15.92 12.2 17.03 13.64 17.03C15.09 17.03 16.22 15.92 16.22 14.48V13.37H17.16A0.74 0.74 0 0 0 17.16 11.9H16.22V10.71C16.22 10.09 16.63 9.68 17.19 9.68C17.76 9.68 18.18 10.09 18.18 10.71V10.88A0.74 0.74 0 0 0 19.66 10.88V10.71C19.66 9.27 18.62 8.2 17.19 8.2C15.77 8.2 14.74 9.27 14.74 10.71V14.48C14.74 15.11 14.28 15.56 13.64 15.56C13.02 15.56 12.58 15.11 12.58 14.48C12.58 13.86 13.02 13.37 13.64 13.37H14.04Z" ${DEEP} fill-rule="evenodd"/>`),
  staticIcon('linuxDisk', (u) => {
    const body = rp([[9, 4], [22, 4], [27, 13.8], [27, 22], [4, 22], [4, 13.8]], KR);
    const front = rr(4, 13.6, 23, 8.4, 1.8);
    return `
      <g filter="${u.sh}"><path d="${body}" fill="${u.loS}"/></g>
      <path d="${body}" ${OL}/>
      <path d="${rr(10.3, 7.6, 10.4, 2.7, CR)}" fill="#fff"/>
      <g filter="${u.hi}"><path d="${front}" fill="${u.upS}"/></g>
      <path d="${front}" ${OL}/>
      <path d="M8.8 17.8H16.4" fill="none" ${DEEPS} stroke-width="1.6" stroke-linecap="round"/>
      <circle cx="22.2" cy="17.8" r="1.25" ${DEEP}/>`;
  }),
  // Linux 结束
  // 自定义开始
  staticIcon('ipswURL', (u) => {
    const disk = [15.5, 12.4, 11.15];
    const globe = circ(...disk);
    const front = frontPiece(disk, disk, 12.5, 1.9);
    return `
      <g filter="${u.sh}"><path d="${globe}" fill="${u.loS}"/></g>
      <path d="${globe}" ${OL}/>
      <path d="${circ(15.5, 12.4, 8.5)}" fill="#fff"/>
      <path d="M15.5 4.4C11.2 7.2 11.3 13.5 14 16.8M15.5 4.4C19.8 7.2 19.7 13.5 17 16.8M7.8 8.9H23.2" fill="none" ${DEEPS} stroke-width="1.6"/>
      <g filter="${u.hi}"><path d="${front}" fill="${u.upS}"/></g>
      <path d="${front}" ${OL}/>
      <path d="M14.4 15.2Q14.4 14.6 15 14.6H16Q16.6 14.6 16.6 15.2V17.1H19.5L16 21.1Q15.5 21.6 15 21.1L11.5 17.1H14.4Z" ${DEEP}/>`;
  }),
  staticIcon('ipswFile', (u) => {
    const back = rp([[4, 6], [11.5, 6], [14, 8.6], [27, 8.6], [27, 23], [4, 23]], [KR, 1.3, 1.3, KR, KR, KR]);
    const file = rp([[10.4, 2.5], [18.6, 2.5], [23, 6.9], [23, 16], [10.4, 16]], [CR, 0.5, 0.5, CR, CR]);
    const front = rr(4, 11.7, 23, 11.3, 1.9);
    const packageTop = rp([[15.5, 12.9], [21.1, 15.6], [15.5, 18.3], [9.9, 15.6]], 0.55);
    const packageLeft = rp([[9.9, 16.8], [14.9, 19.3], [14.9, 22.1], [9.9, 19.7]], 0.5);
    const packageRight = rp([[16.1, 19.3], [21.1, 16.8], [21.1, 19.7], [16.1, 22.1]], 0.5);
    return `
      <g filter="${u.sh}"><path d="${back}" fill="${u.loS}"/></g>
      <path d="${back}" ${OL}/>
      <path d="${file}" fill="${u.upS}"/><path d="${file}" ${OL}/>
      <path d="M17.8 3.1V6.5Q17.8 7.6 18.9 7.6H22.4Z" fill="#fff"/>
      <g filter="${u.hi}"><path d="${front}" fill="${u.upS}"/></g>
      <path d="${front}" ${OL}/>
      <path d="${packageTop}${packageLeft}${packageRight}" ${DEEP}/>`;
  }),
  staticIcon('registry', (u) => {
    const back = cloud([8.5, 9.7, 4.5], [15.5, 7.6, 5.6], [22.5, 9.7, 4.5]);
    const left = rr(5.4, 15, 9.4, 8, 1.7);
    const right = rr(16.2, 15, 9.4, 8, 1.7);
    const top = rr(10.8, 8.05, 9.4, 8, 1.7);
    return `
      <g filter="${u.sh}"><path d="${back}" fill="${u.loS}"/></g>
      <path d="${back}" ${OL}/>
      <g filter="${u.hi}"><path d="${left}${right}" fill="${u.upS}"/></g>
      <path d="${left}${right}" ${OL}/>
      <path d="${top}" fill="${u.upS}"/><path d="${top}" ${OL}/>
      <path d="M13.8 11.5H17.2M8.4 19.6H11.8M19.2 19.6H22.6" fill="none" ${DEEPS} stroke-width="1.6" stroke-linecap="round"/>`;
  }),
  // 自定义结束
];
