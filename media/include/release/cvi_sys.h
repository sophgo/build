/*
 * Copyright (C) Cvitek Co., Ltd. 2019-2020. All rights reserved.
 *
 * File Name: include/cvi_sys.h
 * Description:
 *   MMF Programe Interface for system
 */


#ifndef __CVI_SYS_H__
#define __CVI_SYS_H__


#ifdef __cplusplus
#if __cplusplus
extern "C" {
#endif
#endif /* End of #ifdef __cplusplus */

#include <stdbool.h>
#include <stdint.h>
#include <cvi_comm_sys.h>
#include <cvi_type.h>
#include <cvi_common.h>
#include "cvi_debug.h"

/**
 * @brief system initialization.
 *
 * @return CVI_S32 Return CVI_SUCCESS if succeed.
 */
CVI_S32 CVI_SYS_Init(void);

/**
 * @brief system exit.
 *
 * @return CVI_S32 Return CVI_SUCCESS if succeed.
 */
CVI_S32 CVI_SYS_Exit(void);

/**
 * @brief Bind the two channels.
 *
 * @param pstSrcChn(In), source channel.
 * @param pstDestChn(In), destination channel.
 * @return CVI_S32 Return CVI_SUCCESS if succeed.
 */
CVI_S32 CVI_SYS_Bind(const MMF_CHN_S *pstSrcChn, const MMF_CHN_S *pstDestChn);

/**
 * @brief UnBind the two channels.
 *
 * @param pstSrcChn(In), source channel.
 * @param pstDestChn(In), destination channel.
 * @return CVI_S32 Return CVI_SUCCESS if succeed.
 */
CVI_S32 CVI_SYS_UnBind(const MMF_CHN_S *pstSrcChn, const MMF_CHN_S *pstDestChn);

/**
 * @brief Get source channel by destination channel.
 *
 * @param pstDestChn(In), destination channel.
 * @param pstSrcChn(Out), source channel.
 * @return CVI_S32 Return CVI_SUCCESS if succeed.
 */
CVI_S32 CVI_SYS_GetBindbyDest(const MMF_CHN_S *pstDestChn, MMF_CHN_S *pstSrcChn);

/**
 * @brief Get destination channel by source channel.
 *
 * @param pstSrcChn(In), source channel.
 * @param pstDestChn(Out), all destination channels.
 * @return CVI_S32 Return CVI_SUCCESS if succeed.
 */
CVI_S32 CVI_SYS_GetBindbySrc(const MMF_CHN_S *pstSrcChn, MMF_BIND_DEST_S *pstBindDest);

/**
 * @brief Get MMF version.
 *
 * @param pstVersion(Out), version info.
 * @return CVI_S32 Return CVI_SUCCESS if succeed.
 */
CVI_S32 CVI_SYS_GetVersion(MMF_VERSION_S *pstVersion);

/**
 * @brief Get chip ID.
 *
 * @param pu32ChipId(Out), chip ID.
 * @return CVI_S32 Return CVI_SUCCESS if succeed.
 */
CVI_S32 CVI_SYS_GetChipId(CVI_U32 *pu32ChipId);

/**
 * @brief Get chip version.
 *
 * @param pu32ChipVersion(Out), chip version.
 * @return CVI_S32 Return CVI_SUCCESS if succeed.
 */
CVI_S32 CVI_SYS_GetChipVersion(CVI_U32 *pu32ChipVersion);

/**
 * @brief Get the startup reason.
 *
 * @param pu32PowerOnReason(Out), reason.
 * @return CVI_S32 Return CVI_SUCCESS if succeed.
 */
CVI_S32 CVI_SYS_GetPowerOnReason(CVI_U32 *pu32PowerOnReason);

/**
 * @brief Gets the current timestamp.
 *
 * @param pu64CurPTS(Out), timestamp, microsecond(us).
 * @return CVI_S32 Return CVI_SUCCESS if succeed.
 */
CVI_S32 CVI_SYS_GetCurPTS(CVI_U64 *pu64CurPTS);

/**
 * @brief Alloc ion memory.
 *
 * @param pu64PhyAddr(Out), physical address.
 * @param ppVirAddr(Out), virtual address.
 * @param strName(In), Named the Ion.
 * @param u32Len(In), Length.
 * @return CVI_S32 Return CVI_SUCCESS if succeed.
 */
CVI_S32 CVI_SYS_IonAlloc(CVI_U64 *pu64PhyAddr, CVI_VOID **ppVirAddr, const CVI_CHAR *strName, CVI_U32 u32Len);

/**
 * @brief Alloc cached ion memory.
 *
 * @param pu64PhyAddr(Out), physical address.
 * @param ppVirAddr(Out), virtual address.
 * @param strName(In), Named the Ion.
 * @param u32Len(In), Length.
 * @return CVI_S32 Return CVI_SUCCESS if succeed.
 */
CVI_S32 CVI_SYS_IonAlloc_Cached(CVI_U64 *pu64PhyAddr, CVI_VOID **ppVirAddr,
				 const CVI_CHAR *strName, CVI_U32 u32Len);

/**
 * @brief Free ion memory.
 *
 * @param u64PhyAddr(In), physical address.
 * @param pVirAddr(In), virtual address.
 * @return CVI_S32 Return CVI_SUCCESS if succeed.
 */
CVI_S32 CVI_SYS_IonFree(CVI_U64 u64PhyAddr, CVI_VOID *pVirAddr);

/**
 * @brief Flush cache data to DRAM.
 *
 * @param u64PhyAddr(In), physical address.
 * @param pVirAddr(In), virtual address.
 * @param u32Len(In), Length.
 * @return CVI_S32 Return CVI_SUCCESS if succeed.
 */
CVI_S32 CVI_SYS_IonFlushCache(CVI_U64 u64PhyAddr, CVI_VOID *pVirAddr, CVI_U32 u32Len);

/**
 * @brief Invalid cached data.
 *
 * @param u64PhyAddr(In), physical address.
 * @param pVirAddr(In), virtual address.
 * @param u32Len(In), Length.
 * @return CVI_S32 Return CVI_SUCCESS if succeed.
 */
CVI_S32 CVI_SYS_IonInvalidateCache(CVI_U64 u64PhyAddr, CVI_VOID *pVirAddr, CVI_U32 u32Len);

/**
 * @brief The physical address maps to a virtual address.
 *
 * @param u64PhyAddr(In), physical address.
 * @param u32Size(In), buf size.
 * @return virtual address.
 */
void *CVI_SYS_Mmap(CVI_U64 u64PhyAddr, CVI_U32 u32Size);

/**
 * @brief The physical address maps to a virtual address in cache memory.
 *
 * @param u64PhyAddr(In), physical address.
 * @param u32Size(In), buf size.
 * @return virtual address.
 */
void *CVI_SYS_MmapCache(CVI_U64 u64PhyAddr, CVI_U32 u32Size);

/**
 * @brief Removing an Address Mapping.
 *
 * @param pVirAddr(In), virtual address.
 * @param u32Size(In), buf size.
 * @return CVI_S32 Return CVI_SUCCESS if succeed.
 */
CVI_S32 CVI_SYS_Munmap(void *pVirAddr, CVI_U32 u32Size);

/**
 * @brief Set vi-vpss online mode or offline mode.
 *
 * @param pstVIVPSSMode(In), vi-vpss mode.
 * @return CVI_S32 Return CVI_SUCCESS if succeed.
 */
CVI_S32 CVI_SYS_SetVIVPSSMode(const VI_VPSS_MODE_S *pstVIVPSSMode);

/**
 * @brief Get vi-vpss mode.
 *
 * @param pstVIVPSSMode(Out), vi-vpss mode.
 * @return CVI_S32 Return CVI_SUCCESS if succeed.
 */
CVI_S32 CVI_SYS_GetVIVPSSMode(VI_VPSS_MODE_S *pstVIVPSSMode);

/**
 * @brief Get module name.
 *
 * @param id(In), module ID.
 * @return module name.
 */
const CVI_CHAR *CVI_SYS_GetModName(MOD_ID_E id);

/**
 * @brief Set AOV mode.
 *
 * @param bMode(In), CVI_TRUE: AOV mode,  CVI_FALSE: normal mode.
 * @return CVI_S32 Return CVI_SUCCESS if succeed.
 */
CVI_S32 CVI_SYS_SetAOVMode(CVI_BOOL bMode);

/**
 * @brief Get AOV mode.
 *
 * @return CVI_TRUE: AOV mode,  CVI_FALSE: normal mode
 */
CVI_BOOL CVI_SYS_GetAOVMode(CVI_VOID);

/**
 * @brief Set modules log level.
 *
 * @param pstConf(In), log level config.
 * @return CVI_S32 Return CVI_SUCCESS if succeed.
 */
CVI_S32 CVI_LOG_SetLevelConf(LOG_LEVEL_CONF_S *pstConf);

/**
 * @brief Get modules log level.
 *
 * @param pstConf(Out), log level config.
 * @return CVI_S32 Return CVI_SUCCESS if succeed.
 */
CVI_S32 CVI_LOG_GetLevelConf(LOG_LEVEL_CONF_S *pstConf);

/**
 * @brief Register a callback for thermal frame-drop FPS changes.
 *
 * The callback runs in the internal thermal monitor thread and must return
 * quickly. Do not call blocking MPI APIs from it, and never call
 * CVI_SYS_StopThermalThread() inside it (the stop path joins this thread).
 *
 * @param setFPS(In), callback invoked with the target FPS, 0 restores the original
 *        frame rate. Pass NULL to unregister; cooling is still applied without a callback.
 */
void CVI_SYS_RegisterThermalCallback(void (*setFPS)(int));

/**
 * @brief Start the user-space thermal frame-drop monitor thread.
 *
 * Only one monitor thread exists per process: calling this while it is running
 * returns CVI_FAILURE. The thread snapshots the FPS configuration on start, so
 * call CVI_SYS_SetThermalFpsCfg() before starting.
 *
 * @return CVI_S32 Return CVI_SUCCESS if succeed, CVI_FAILURE if already running
 *         or if thread creation failed.
 */
CVI_S32 CVI_SYS_StartThermalThread(void);

/**
 * @brief Stop the user-space thermal frame-drop monitor thread.
 *
 * Blocks until the monitor thread exits and any in-flight callback returns.
 * Safe to call after the thread has already exited; returns CVI_FAILURE if it
 * was never started or is already stopped. Do not call from the callback.
 *
 * @return CVI_S32 Return CVI_SUCCESS if succeed, CVI_FAILURE if not running.
 */
CVI_S32 CVI_SYS_StopThermalThread(void);

/**
 * @brief Set the per-zone target FPS levels used by thermal frame drop.
 *
 * Values are copied and indexed by thermal zone 0..3, where zone 0 means no
 * frame drop. Up to 4 entries are kept (larger counts are clamped); zones
 * without a supplied value keep the built-in default (15/5/1 for zones 1..3).
 * Call before CVI_SYS_StartThermalThread(), which snapshots the configuration.
 *
 * @param fps(In), FPS array indexed by thermal zone.
 * @param count(In), number of valid entries, clamped to 4; <= 0 or NULL restores
 *        the built-in default.
 * @return CVI_S32 Return CVI_SUCCESS if succeed.
 */
CVI_S32 CVI_SYS_SetThermalFpsCfg(const int *fps, int count);

#ifdef __cplusplus
#if __cplusplus
}
#endif
#endif /* End of #ifdef __cplusplus */

#endif /*__CVI_SYS_H__ */

