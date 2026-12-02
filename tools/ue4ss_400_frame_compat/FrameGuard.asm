; Entered from UE4SS's UFunction hook before it reads or marshals script arguments.
; rbx = hook table entry, r14 = UFunction, r15 = original FFrame.
; r12 (object) and rsi (result) are the arguments needed by UE4SS's existing
; call-through branch. The guard uses no stack space and makes no calls.
OPTION CASEMAP:NONE
.code
PUBLIC FrameGuard, JumpOriginal, JumpContinue, FrameGuardEnd

FrameGuard LABEL BYTE
    cmp qword ptr [r15+20h], 0              ; FFrame::Code
    je ContinueHook

    mov r10, gs:[60h]                      ; Process Environment Block
    mov r10, [r10+10h]                      ; Main image base
    mov eax, [r10+3Ch]
    lea r11, [r10+rax]
    cmp dword ptr [r11+8], 6B072F6Dh        ; Steam CL-304629 PE timestamp
    jne ContinueHook
    cmp dword ptr [r11+50h], 1D40B000h     ; Steam CL-304629 SizeOfImage
    jne ContinueHook

    lea r11, [r10+62C5090h]
    mov rax, [rbx+18h]                      ; Saved original UFunction handler
    cmp rax, r11
    jne ContinueHook
    cmp dword ptr [r14+0B8h], 11            ; UFunction::Script.Num()
    jne ContinueHook
    cmp dword ptr [r14+100h], 0C020400h    ; UFunction::FunctionFlags
    jne ContinueHook
    cmp dword ptr [r14+104h], 00100002h    ; NumParms = 2, ParmsSize = 16
    jne ContinueHook

JumpOriginal LABEL BYTE
    jmp NEAR PTR OriginalTarget

ContinueHook:
    ; Replay the two instructions covered by the detour on the regular path.
    mov rsi, r15
    mov [rbp+70h], r15
JumpContinue LABEL BYTE
    jmp NEAR PTR ContinueTarget
FrameGuardEnd LABEL BYTE

; The packager redirects these jumps to UE4SS's existing code.
OriginalTarget:
    int 3
ContinueTarget:
    int 3
END
