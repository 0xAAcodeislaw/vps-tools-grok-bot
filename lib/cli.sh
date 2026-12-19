#!/usr/bin/env bash
# CLI parsing and dispatch.

vt_parse_global_flags() {
    VT_ARGS=()
    local arg
    for arg in "$@"; do
        case "$arg" in
            --yes|-y) VPS_ASSUME_YES=1 ;;
            --no-clear) VPS_NO_CLEAR=1 ;;
            --no-color) VPS_NO_COLOR=1; vt_init_colors ;;
            --noninteractive) VPS_NONINTERACTIVE=1 ;;
            *) VT_ARGS+=("$arg") ;;
        esac
    done
}

vt_dispatch() {
    local cmd="${VT_ARGS[0]:-}"
    local sub="${VT_ARGS[1]:-}"
    case "$cmd" in
        "")
            main_menu
            ;;
        info)
            sys_info
            ;;
        update)
            if [ "$sub" = "--yes" ]; then
                VPS_ASSUME_YES=1
            fi
            sys_update
            ;;
        clean)
            if [ "$sub" = "--yes" ]; then
                VPS_ASSUME_YES=1
            fi
            sys_clean
            ;;
        tools) basic_tools ;;
        bbr) bbr_menu ;;
        docker) docker_menu ;;
        test) test_menu ;;
        sys) sys_tools_menu ;;
        upgrade)
            if [ "$sub" = "--yes" ] || assume_yes; then
                VPS_ASSUME_YES=1
                script_do_update
            else
                script_update_menu
            fi
            ;;
        version|-v|--version)
            printf 'vps-tools v%s\n' "$VERSION"
            ;;
        -h|--help|help)
            show_help
            ;;
        *)
            printf '未知参数: %s\n' "$cmd"
            show_help
            return 1
            ;;
    esac
}

vt_main() {
    vt_parse_global_flags "$@"
    vt_dispatch
}
