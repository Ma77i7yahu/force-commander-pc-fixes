# Force Commander: unstretched BHCI contents (focom.exe), lives in the .fcbh section at VA 0x9A2000.
#
# With the widescreen patch the in-mission HUD (BHCI) is spread across the wide screen. Its silver
# frame is fine stretched, but the portraits, icons, buttons and text inside the boxes look squashed.
# Every HUD piece is its own Direct3D 7 vertex buffer drawn with DrawIndexedPrimitiveVB under the ortho
# camera (virtual 3200 x 2400 space, y down): the frame is multi-vertex meshes (FVF 0x112), the box
# contents are textured quads and text strings (FVF 0x142). While a mission runs, each content piece is
# drawn with its world matrix narrowed by K (= (4/3) / aspect, 0.75 at 16:9, written by the installer)
# around the piece's own centre, so it keeps its place and click area. Left alone: the frame, untextured
# bars and backing (FVF 0x42), anything above the panel (y < 1450), pieces wider than 600, the minimap
# (clicks map onto it) and three frame-like quads (exact bounding boxes in excl).
#
# Needs the menus patch (.fcmn): "mission running" = its last_sim (0x9A1058) within RUN_MS.
#
# Hooks: 0x771640 ortho projection entry, 0x7714D0 perspective projection entry, 0x74FD10 renderer
# SetWorld (device = [[renderer + 0x148]]; its vtable slot DrawIndexedPrimitiveVB (0x80) is pointed
# here, re-checked every call).

        .intel_syntax noprefix
        .set BASE, 0x9A2000
        .set LAST_SIM, 0x9A1058
        .set RUN_MS, 300
        .set GetTickCount_iat, 0x7C3060
        .set GetProcAddress_iat, 0x7C310C
        .set GetModuleHandleA_iat, 0x7C3144

        .text
_start:
ortho_hook:
        mov     dword ptr ds:cur_cam, 2
        sub     esp, 0x48               # replayed
        mov     edx, ecx
        push    0x771645
        ret

persp_hook:
        mov     dword ptr ds:cur_cam, 1
        sub     esp, 0x50               # replayed
        mov     edx, ecx
        push    0x7714D5
        ret

world_hook:
        mov     eax, [ecx + 0x148]
        test    eax, eax
        jz      9f
        mov     eax, [eax]
        test    eax, eax
        jz      9f
        mov     eax, [eax]              # device vtable
        test    eax, eax
        jz      9f
        cmp     dword ptr [eax + 0x80], offset stub_va
        je      9f
        pushad
        call    patch_vtbl
        popad
9:      push    ebx                     # replayed
        mov     ebx, [esp + 8]
        push    0x74FD15
        ret

# eax = device vtable
patch_vtbl:
        mov     esi, eax
        mov     eax, ds:vprot
        test    eax, eax
        jnz     1f
        push    offset s_k32
        call    [GetModuleHandleA_iat]
        push    offset s_vp
        push    eax
        call    [GetProcAddress_iat]
        mov     ds:vprot, eax
        test    eax, eax
        jz      9f
1:      push    offset oldprot
        push    0x40
        push    0x100
        push    esi
        call    eax                     # VirtualProtect(vtable, 0x100, PAGE_EXECUTE_READWRITE, &old)
        test    eax, eax
        jz      9f
        mov     eax, [esi + 0x80]
        mov     ds:orig, eax
        mov     dword ptr [esi + 0x80], offset stub_va
9:      ret

# DrawIndexedPrimitiveVB(this, type, vb, start, num, idx, icount, flags)
stub:
        cmp     dword ptr ds:cur_cam, 2
        jne     0f
        pushad
        mov     dword ptr ds:sq, 0
        call    [GetTickCount_iat]
        sub     eax, ds:LAST_SIM
        cmp     eax, RUN_MS
        jae     8f                      # no mission running
        mov     ebx, [esp + 0x2C]       # vb
        mov     dword ptr ds:desc, 16
        push    offset desc
        push    ebx
        mov     eax, [ebx]
        call    [eax + 0x18]            # GetVertexBufferDesc
        test    eax, eax
        jnz     8f
        cmp     dword ptr ds:desc + 8, 0x142
        jne     8f
        push    0
        push    offset lockptr
        push    0x811                   # WAIT | READONLY | NOSYSLOCK
        push    ebx
        mov     eax, [ebx]
        call    [eax + 0x0C]            # Lock
        test    eax, eax
        jnz     8f
        # bbox over start .. start + num, stride 24 (FVF 0x142: xyz, diffuse, uv)
        mov     esi, [esp + 0x30]
        imul    esi, esi, 24
        add     esi, ds:lockptr
        mov     ecx, [esp + 0x34]
        test    ecx, ecx
        jz      7f
        cmp     ecx, 4096
        jbe     2f
        mov     ecx, 4096
2:      movss   xmm0, [esi]             # min x
        movss   xmm1, xmm0              # max x
        movss   xmm2, [esi + 4]         # min y
3:      movss   xmm4, [esi]
        minss   xmm0, xmm4
        maxss   xmm1, xmm4
        minss   xmm2, [esi + 4]
        add     esi, 24
        loop    3b
        movss   ds:minx, xmm0
        movss   ds:maxx, xmm1
        movss   ds:miny, xmm2
        call    decide
7:      push    ebx
        mov     eax, [ebx]
        call    [eax + 0x10]            # Unlock
8:      popad
        cmp     dword ptr ds:sq, 0
        jne     1f
0:      jmp     [orig]
1:      pop     dword ptr ds:sq_ret
        call    [orig]                  # stdcall, pops the 8 args
        push    eax
        push    offset saved
        push    1
        push    dword ptr ds:dev
        mov     eax, ds:dev
        mov     eax, [eax]
        call    [eax + 0x2C]            # SetTransform(WORLD, saved)
        pop     eax
        jmp     [sq_ret]

# inside stub's pushad frame: this = [esp + 0x28]
decide:
        movss   xmm2, ds:miny
        comiss  xmm2, ds:c_top
        jb      9f
        movss   xmm3, xmm1
        subss   xmm3, xmm0
        comiss  xmm3, ds:c_maxw
        ja      9f
        comiss  xmm1, ds:c_mapx         # minimap: right edge <= 800 and top >= 1600
        ja      1f
        comiss  xmm2, ds:c_mapy
        jae     9f
1:      mov     esi, offset excl
2:      mov     eax, [esi]
        cmp     eax, -1
        je      3f
        cmp     eax, ds:minx
        jne     4f
        mov     eax, [esi + 4]
        cmp     eax, ds:maxx
        jne     4f
        mov     eax, [esi + 8]
        cmp     eax, ds:miny
        je      9f
4:      add     esi, 12
        jmp     2b
3:      mov     eax, [esp + 0x28]
        mov     ds:dev, eax
        push    offset saved
        push    1
        push    eax
        mov     ecx, [eax]
        call    [ecx + 0x30]            # GetTransform(WORLD)
        test    eax, eax
        jnz     9f
        # x' = K x + (1 - K) c, c = (minx + maxx) / 2:  row0 *= K, row3 += (1 - K) c row0
        movss   xmm3, ds:K
        movss   xmm2, ds:c_one
        subss   xmm2, xmm3
        movss   xmm4, ds:minx
        addss   xmm4, ds:maxx
        mulss   xmm4, ds:c_half
        mulss   xmm2, xmm4
        mov     esi, offset saved
        mov     edi, offset squeezed
        mov     ecx, 16
        rep movsd
        xor     ecx, ecx
5:      movss   xmm0, ds:saved[ecx*4]
        movss   xmm1, xmm0
        mulss   xmm0, xmm3
        movss   ds:squeezed[ecx*4], xmm0
        mulss   xmm1, xmm2
        addss   xmm1, ds:saved + 48[ecx*4]
        movss   ds:squeezed + 48[ecx*4], xmm1
        inc     ecx
        cmp     ecx, 4
        jb      5b
        mov     eax, ds:dev
        push    offset squeezed
        push    1
        push    eax
        mov     ecx, [eax]
        call    [ecx + 0x2C]            # SetTransform(WORLD, squeezed)
        test    eax, eax
        jnz     9f
        mov     dword ptr ds:sq, 1
9:      ret

        .p2align 2
L_K:      .float 0.75                   # (4/3) / aspect, written by the installer
L_excl:   .float 845, 1330, 1960        # leader box backdrop
          .float 3000, 3200, 1470       # SCORE tab
          .float 0, 200, 1470           # MAP tab
          .long -1
L_c_top:  .float 1450
L_c_maxw: .float 600
L_c_mapx: .float 800
L_c_mapy: .float 1600
L_c_one:  .float 1.0
L_c_half: .float 0.5
L_s_k32:  .asciz "kernel32.dll"
L_s_vp:   .asciz "VirtualProtect"
        .p2align 2
L_orig:     .long 0
L_cur_cam:  .long 0
L_vprot:    .long 0
L_oldprot:  .long 0
L_sq:       .long 0
L_sq_ret:   .long 0
L_dev:      .long 0
L_lockptr:  .long 0
L_minx:     .long 0
L_maxx:     .long 0
L_miny:     .long 0
L_desc:     .long 0, 0, 0, 0
L_saved:    .fill 16, 4, 0
L_squeezed: .fill 16, 4, 0

        .irp n, K, excl, c_top, c_maxw, c_mapx, c_mapy, c_one, c_half, s_k32, s_vp, orig, cur_cam, vprot, oldprot, sq, sq_ret, dev, lockptr, minx, maxx, miny, desc, saved, squeezed
        .set \n, BASE + L_\n - _start
        .endr
        .set stub_va, BASE + stub - _start
