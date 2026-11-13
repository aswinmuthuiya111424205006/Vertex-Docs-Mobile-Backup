import { AppError } from "../../errors/app-error";
import {
  ConversionOptions,
  ConversionResult,
  ConversionTarget,
} from "../../types/conversion.types";
import { PdfToDocxService } from "./pdf-to-docx.service";
import { PdfToXlsxService } from "./pdf-to-xlsx.service";
import { PdfToPptxService } from "./pdf-to-pptx.service";

export class DocumentConverterService {
  /**
   * Universal conversion orchestrator for Document IR powered exports.
   * Dispatches PDF conversion requests to dedicated, modular format generators.
   */
  public static async convert(
    buffer: Buffer,
    target: ConversionTarget,
    options: ConversionOptions = {}
  ): Promise<ConversionResult> {
    switch (target) {
      case "docx":
        return PdfToDocxService.convert(buffer, options);
      case "xlsx":
        return PdfToXlsxService.convert(buffer, options);
      case "pptx":
        return PdfToPptxService.convert(buffer, options);
      default:
        throw new AppError(400, "BadRequest", `Unsupported conversion target: ${target}`);
    }
  }

  public static async convertToDocx(
    buffer: Buffer,
    options: ConversionOptions = {}
  ): Promise<ConversionResult> {
    return PdfToDocxService.convert(buffer, options);
  }

  public static async convertToXlsx(
    buffer: Buffer,
    options: ConversionOptions = {}
  ): Promise<ConversionResult> {
    return PdfToXlsxService.convert(buffer, options);
  }

  public static async convertToPptx(
    buffer: Buffer,
    options: ConversionOptions = {}
  ): Promise<ConversionResult> {
    return PdfToPptxService.convert(buffer, options);
  }
}
