/*
 * mini_dma_bram_cli.c
 * Userspace DMA control using AXI BRAM as source/dest buffer
 * with configurable SRC/DST/LEN from command line
 *
 * Build:
 *     gcc -o mini_dma_bram_cli mini_dma_bram_cli.c
 *
 * Run (vd):
 *     sudo ./mini_dma_bram_cli 0x0000 0x2000 4096
 *        -> SRC_OFFSET = 0x0000, DST_OFFSET = 0x2000, LEN = 4096 bytes
 */

#include <stdio.h>
#include <stdint.h>
#include <stdlib.h>
#include <unistd.h>
#include <fcntl.h>
#include <sys/mman.h>
#include <errno.h>
#include <string.h>

// ===============================================================
// DMA REGISTER MAP  (PHẢI TRÙNG VỚI RTL dma_axi_lite_slave.v)
// ===============================================================

#define DMA_BASE_ADDR      0xA0000000UL   // <-- CHỈNH THEO Address Editor
#define DMA_REG_SIZE       0x100          // 256B là đủ

#define REG_CONTROL        0x00
#define REG_SRC_ADDR       0x04
#define REG_DST_ADDR       0x08
#define REG_LEN            0x0C
#define REG_STATUS         0x10

// CONTROL bits
#define CTRL_START         (1u<<0)
#define CTRL_RESET         (1u<<1)
#define CTRL_IRQ_EN        (1u<<8)

// STATUS bits (khớp dma_axi_lite_slave)
#define STAT_DONE          (1u<<0)
#define STAT_BUSY          (1u<<1)
#define STAT_ERR           (1u<<2)
#define STAT_RD_ERR        (1u<<3)
#define STAT_WR_ERR        (1u<<4)


// ===============================================================
// AXI BRAM REGION
// ===============================================================
//
// Lấy trong Vivado Address Editor:
//    BRAM_BASE_PHYS = base address của AXI BRAM Controller
//    BRAM_TOTAL_SIZE = đúng kích thước memory map (vd: 16KB = 0x4000)
//
#define BRAM_BASE_PHYS     0x40000000UL   // <-- CHỈNH THEO Address Editor
#define BRAM_TOTAL_SIZE    0x00004000UL   // 16KB BRAM (ví dụ)

// ===============================================================
int mem_fd;
void *dma_regs;
void *bram_virt;

// ===============================================================
// REGISTER ACCESS
// ===============================================================
static inline void dma_write(uint32_t off, uint32_t val)
{
    *(volatile uint32_t*)((uint8_t*)dma_regs + off) = val;
}

static inline uint32_t dma_read(uint32_t off)
{
    return *(volatile uint32_t*)((uint8_t*)dma_regs + off);
}

// ===============================================================
// MAP DMA REGISTERS
// ===============================================================
int map_dma_regs(void)
{
    dma_regs = mmap(NULL,
                    DMA_REG_SIZE,
                    PROT_READ | PROT_WRITE,
                    MAP_SHARED,
                    mem_fd,
                    DMA_BASE_ADDR);

    if (dma_regs == MAP_FAILED) {
        perror("mmap DMA regs");
        return -1;
    }
    printf("✓ DMA registers mapped: virt=%p  phys=0x%08lX\n",
           dma_regs, (unsigned long)DMA_BASE_ADDR);
    return 0;
}

// ===============================================================
// MAP AXI BRAM
// ===============================================================
int map_bram(void)
{
    long  page_size = sysconf(_SC_PAGESIZE);
    off_t page_base = BRAM_BASE_PHYS & ~(page_size - 1);
    off_t page_off  = BRAM_BASE_PHYS - page_base;
    size_t map_size = BRAM_TOTAL_SIZE + page_off;

    void *base = mmap(NULL,
                      map_size,
                      PROT_READ | PROT_WRITE,
                      MAP_SHARED,
                      mem_fd,
                      page_base);

    if (base == MAP_FAILED) {
        perror("mmap BRAM");
        return -1;
    }

    bram_virt = (uint8_t*)base + page_off;

    printf("✓ BRAM mapped: virt=%p  phys=0x%08lX  size=0x%lX\n",
           bram_virt,
           (unsigned long)BRAM_BASE_PHYS,
           (unsigned long)BRAM_TOTAL_SIZE);

    return 0;
}

// ===============================================================
// DMA TEST: copy trong BRAM với offset & len do user chọn
// ===============================================================
int dma_test_bram(uint32_t src_offset,
                  uint32_t dst_offset,
                  uint32_t len_bytes)
{
    if (len_bytes == 0) {
        fprintf(stderr, "❌ LEN = 0 là không hợp lệ\n");
        return -1;
    }

    // kiểm tra không vượt quá BRAM
    if (src_offset + len_bytes > BRAM_TOTAL_SIZE) {
        fprintf(stderr,
                "❌ SRC vượt BRAM: src_offset(0x%X) + len(0x%X) > BRAM_TOTAL_SIZE(0x%X)\n",
                src_offset, len_bytes, BRAM_TOTAL_SIZE);
        return -1;
    }
    if (dst_offset + len_bytes > BRAM_TOTAL_SIZE) {
        fprintf(stderr,
                "❌ DST vượt BRAM: dst_offset(0x%X) + len(0x%X) > BRAM_TOTAL_SIZE(0x%X)\n",
                dst_offset, len_bytes, BRAM_TOTAL_SIZE);
        return -1;
    }

    if (len_bytes % 4 != 0) {
        fprintf(stderr,
                "⚠️ LEN không chia hết cho 4, sẽ bị cắt về word: %u -> %u\n",
                len_bytes, len_bytes & ~0x3u);
    }

    uint32_t len_words = len_bytes / 4;
    if (len_words == 0) {
        fprintf(stderr, "❌ LEN quá nhỏ (<4 bytes)\n");
        return -1;
    }

    // Con trỏ ảo trong BRAM
    uint32_t *src = (uint32_t*)((uint8_t*)bram_virt + src_offset);
    uint32_t *dst = (uint32_t*)((uint8_t*)bram_virt + dst_offset);

    // Địa chỉ vật lý cho DMA
    uintptr_t src_phys = BRAM_BASE_PHYS + src_offset;
    uintptr_t dst_phys = BRAM_BASE_PHYS + dst_offset;

    printf("\n=== DMA TEST on BRAM ===\n");
    printf("SRC phys = 0x%08lX (offset 0x%08X)\n",
           (unsigned long)src_phys, src_offset);
    printf("DST phys = 0x%08lX (offset 0x%08X)\n",
           (unsigned long)dst_phys, dst_offset);
    printf("LEN      = %u words (%u bytes)\n",
           len_words, len_words * 4);

    // 1) Init data
    printf("[APP] Initialize SRC pattern and clear DST...\n");
    for (uint32_t i = 0; i < len_words; i++) {
        src[i] = 0x11110000u + i;
        dst[i] = 0xDEADBEEFu;
    }

    // 2) Program DMA registers
    printf("[APP] Configure DMA registers...\n");
    dma_write(REG_SRC_ADDR, src_phys);
    dma_write(REG_DST_ADDR, dst_phys);
    dma_write(REG_LEN,      len_words);

    // (optional) clear status nếu RTL hỗ trợ; hiện tại STATUS chỉ read-only nên bỏ.

    // 3) Start DMA
    printf("[APP] Start DMA...\n");
    dma_write(REG_CONTROL, CTRL_START | CTRL_IRQ_EN);

    // 4) Poll STATUS
    uint32_t status;
    int timeout = 2000000;
    int done    = 0;

    printf("[APP] Waiting for DMA DONE...\n");

    while (timeout-- > 0) {
        status = dma_read(REG_STATUS);

        if (status & STAT_ERR) {
            printf("❌ DMA ERROR STATUS = 0x%08X\n", status);
            return -1;
        }
        if (status & STAT_RD_ERR) {
            printf("❌ DMA READ ERROR STATUS = 0x%08X\n", status);
            return -1;
        }
        if (status & STAT_WR_ERR) {
            printf("❌ DMA WRITE ERROR STATUS = 0x%08X\n", status);
            return -1;
        }

        if (status & STAT_DONE) {
            printf("✓ DMA DONE STATUS = 0x%08X\n", status);
            done = 1;
            break;
        }

        usleep(5);
    }

    if (!done) {
        printf("❌ DMA TIMEOUT STATUS = 0x%08X\n", status);
        return -1;
    }

    // 5) Verify data
    printf("[APP] Verifying data SRC vs DST...\n");
    int err = 0;
    for (uint32_t i = 0; i < len_words; i++) {
        uint32_t s = src[i];
        uint32_t d = dst[i];
        if (s != d) {
            if (err < 10) {
                printf("Mismatch %u: src=0x%08X dst=0x%08X\n", i, s, d);
            }
            err++;
        }
    }

    if (err == 0) {
        printf("✓ DATA OK (all %u words match)\n", len_words);
        return 0;
    } else {
        printf("❌ DATA FAIL, mismatches = %d\n", err);
        return -1;
    }
}

// ===============================================================
int main(int argc, char *argv[])
{
    printf("\n=====================================\n");
    printf(" Userspace DMA Test on AXI BRAM (CLI)\n");
    printf("  Control SRC/DST/LEN by yourself\n");
    printf("=====================================\n");

    if (argc != 4) {
        fprintf(stderr,
            "Usage:\n"
            "  sudo %s <src_offset> <dst_offset> <len_bytes>\n"
            "Notes:\n"
            "  - offset & len có thể dùng decimal hoặc 0x... (strtoul base 0)\n"
            "  - tất cả tính trong vùng BRAM (base 0x%08lX, size 0x%X)\n"
            "Ví dụ:\n"
            "  sudo %s 0x0000 0x2000 4096\n",
            argv[0], (unsigned long)BRAM_BASE_PHYS, argv[0]);
        return 1;
    }

    // parse tham số (base = 0 cho phép 10 hoặc 16)
    uint32_t src_offset = (uint32_t)strtoul(argv[1], NULL, 0);
    uint32_t dst_offset = (uint32_t)strtoul(argv[2], NULL, 0);
    uint32_t len_bytes  = (uint32_t)strtoul(argv[3], NULL, 0);

    printf("[APP] SRC_OFFSET = 0x%08X\n", src_offset);
    printf("[APP] DST_OFFSET = 0x%08X\n", dst_offset);
    printf("[APP] LEN_BYTES  = %u (0x%X)\n", len_bytes, len_bytes);

    mem_fd = open("/dev/mem", O_RDWR | O_SYNC);
    if (mem_fd < 0) {
        perror("open /dev/mem");
        return 1;
    }

    if (map_dma_regs() < 0) {
        close(mem_fd);
        return 1;
    }

    if (map_bram() < 0) {
        munmap(dma_regs, DMA_REG_SIZE);
        close(mem_fd);
        return 1;
    }

    int ret = dma_test_bram(src_offset, dst_offset, len_bytes);

    munmap(dma_regs, DMA_REG_SIZE);
    close(mem_fd);

    printf("\nRESULT: %s\n", (ret == 0) ? "PASS" : "FAIL");
    return ret;
}
