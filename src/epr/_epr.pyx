# cython: langyage_level=3str

# PyEPR - Python bindings for ENVISAT Product Reader API
#
# Copyright (C) 2011-2026, Antonio Valentino <antonio.valentino@tiscali.it>
#
# This file is part of PyEPR.
#
# PyEPR is free software: you can redistribute it and/or modify
# it under the terms of the GNU General Public License as published by
# the Free Software Foundation, either version 3 of the License, or
# (at your option) any later version.
#
# PyEPR is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
# GNU General Public License for more details.
#
# You should have received a copy of the GNU General Public License
# along with PyEPR.  If not, see <http://www.gnu.org/licenses/>.


"""Python bindings for ENVISAT Product Reader C API."""

from posix.stdio cimport fileno

cimport numpy as np
from libc cimport errno, stdio
from libc cimport string as cstring
from libc.stdio cimport FILE
from cpython.object cimport PyObject_AsFileDescriptor
from cpython.weakref cimport PyWeakref_NewRef

from ._epr cimport *

np.import_array()

import os
import sys
import atexit
from collections import namedtuple

import numpy as np


cdef bint SWAP_BYTES = (sys.byteorder == "little")

# internal utils
_DEFAULT_FS_ENCODING = sys.getfilesystemencoding()


cdef inline bytes _to_bytes(str s, encoding="UTF-8"):
    return s.encode(encoding)


cdef inline str _to_str(bytes b, encoding="UTF-8"):
    return b.decode(encoding)


# utils
EPRTime = namedtuple("EPRTime", ("days", "seconds", "microseconds"))
MJD = np.dtype(
    [
        ("days", f"i{sizeof(int)}"),
        ("seconds", f"u{sizeof(uint)}"),
        ("microseconds", f"u{sizeof(uint)}"),
    ]
)

EPR_C_API_VERSION = _to_str(EPR_PRODUCT_API_VERSION_STR, "ascii")

# EPR_DataTypeId
E_TID_UNKNOWN = e_tid_unknown
E_TID_UCHAR = e_tid_uchar
E_TID_CHAR = e_tid_char
E_TID_USHORT = e_tid_ushort
E_TID_SHORT = e_tid_short
E_TID_UINT = e_tid_uint
E_TID_INT = e_tid_int
E_TID_FLOAT = e_tid_float
E_TID_DOUBLE = e_tid_double
E_TID_STRING = e_tid_string
E_TID_SPARE = e_tid_spare
E_TID_TIME = e_tid_time

# EPR_SampleModel
E_SMOD_1OF1 = e_smod_1OF1
E_SMOD_1OF2 = e_smod_1OF2
E_SMOD_2OF2 = e_smod_2OF2
E_SMOD_3TOI = e_smod_3TOI
E_SMOD_2TOF = e_smod_2TOF

# EPR_ScalingMethod
E_SMID_NON = e_smid_non
E_SMID_LIN = e_smid_lin
E_SMID_LOG = e_smid_log

# EPR magic IDs
_EPR_MAGIC_PRODUCT_ID = EPR_MAGIC_PRODUCT_ID
_EPR_MAGIC_DATASET_ID = EPR_MAGIC_DATASET_ID
_EPR_MAGIC_BAND_ID = EPR_MAGIC_BAND_ID
_EPR_MAGIC_RECORD = EPR_MAGIC_RECORD
_EPR_MAGIC_FIELD = EPR_MAGIC_FIELD
_EPR_MAGIC_RASTER = EPR_MAGIC_RASTER
_EPR_MAGIC_FLAG_DEF = EPR_MAGIC_FLAG_DEF


cdef np.NPY_TYPES _epr_to_numpy_type_id(EPR_DataTypeId epr_type):
    if epr_type == e_tid_uchar:
        return np.NPY_UBYTE
    if epr_type == e_tid_char:
        return np.NPY_BYTE
    if epr_type == e_tid_ushort:
        return np.NPY_USHORT
    if epr_type == e_tid_short:
        return np.NPY_SHORT
    if epr_type == e_tid_uint:
        return np.NPY_UINT
    if epr_type == e_tid_int:
        return np.NPY_INT
    if epr_type == e_tid_float:
        return np.NPY_FLOAT
    if epr_type == e_tid_double:
        return np.NPY_DOUBLE
    if epr_type == e_tid_string:
        return np.NPY_STRING

    return np.NPY_NOTYPE


_DTYPE_MAP = {
    E_TID_UCHAR:   np.uint8,
    E_TID_CHAR:    np.int8,
    E_TID_USHORT:  np.uint16,
    E_TID_SHORT:   np.int16,
    E_TID_UINT:    np.uint32,
    E_TID_INT:     np.int32,
    E_TID_FLOAT:   np.float32,
    E_TID_DOUBLE:  np.float64,
    E_TID_STRING:  np.bytes_,
    E_TID_TIME:    MJD,
    E_TID_SPARE:   None,
    E_TID_UNKNOWN: None,
}


_METHOD_MAP = {
    E_SMID_NON: "NONE",
    E_SMID_LIN: "LIN",
    E_SMID_LOG: "LOG",
}


_MODEL_MAP = {
    E_SMOD_1OF1: "1OF1",
    E_SMOD_1OF2: "1OF2",
    E_SMOD_2OF2: "2OF2",
    E_SMOD_3TOI: "3TOI",
    E_SMOD_2TOF: "2TOF",
}


ctypedef fused T:
    np.uint8_t
    np.int8_t
    np.uint16_t
    np.int16_t
    np.uint32_t
    np.int32_t
    np.float32_t
    np.float64_t
    np.npy_byte


cdef const void* _view_to_ptr(T[:] a):
    return &a[0]


cdef const void* _to_ptr(np.ndarray a, EPR_DataTypeId etype):
    cdef const void *p = NULL
    if etype == e_tid_uchar:
        p = _view_to_ptr[np.uint8_t](a)
    elif etype == e_tid_char:
        p = _view_to_ptr[np.int8_t](a)
    elif etype == e_tid_ushort:
        p = _view_to_ptr[np.uint16_t](a)
    elif etype == e_tid_short:
        p = _view_to_ptr[np.int16_t](a)
    elif etype == e_tid_uint:
        p = _view_to_ptr[np.uint32_t](a)
    elif etype == e_tid_int:
        p = _view_to_ptr[np.int32_t](a)
    elif etype == e_tid_float:
        p = _view_to_ptr[np.float32_t](a)
    elif etype == e_tid_double:
        p = _view_to_ptr[np.float64_t](a)
    elif etype == e_tid_string:
        p = _view_to_ptr[np.npy_byte](a)
    else:
        raise ValueError("unexpected type ID: {etype}")

    return p


class EPRError(Exception):
    """EPR API error."""

    def __init__(self, message="", code=None, *args, **kargs):
        """__init__(self, message="", code=None, *args, **kargs)"""

        super(EPRError, self).__init__(message, code, *args, **kargs)

        #: EPR API error code
        self.code = code


class EPRValueError(EPRError, ValueError):
    pass


cdef pyepr_check_errors():
    cdef int code
    cdef str msg
    code = epr_get_last_err_code()
    if code != e_err_none:
        msg = _to_str(<char*>epr_get_last_err_message(), "ascii")
        epr_clear_err()

        # @TODO: if not msg: msg = EPR_ERR_MSG[code]
        if (e_err_invalid_product_id <= code <= e_err_invalid_keyword_name or
            code in (e_err_null_pointer,
                     e_err_illegal_arg,
                     e_err_index_out_of_range)):
            raise EPRValueError(msg, code)
        else:
            raise EPRError(msg, code)


cdef pyepr_null_ptr_error(str msg="null pointer"):
    cdef int code
    cdef str eprmsg = _to_str(<char*>epr_get_last_err_message(), "ascii")

    code = epr_get_last_err_code()

    epr_clear_err()

    raise EPRValueError(f"{msg}: {eprmsg}", code=code if code else None)


# https://stackoverflow.com/questions/1603916/close-a-file-pointer-without-closing-the-underlying-file-descriptor
cdef FILE* pyepr_get_file_stream(object ostream) except NULL:
    # The returned stream can be safely closed
    cdef FILE* fstream = NULL
    cdef int fileno_ = -1

    if ostream is None:
        ostream = sys.stdout

    try:
        ostream.flush()
    except AttributeError as exc:
        raise TypeError(str(exc))
    else:
        fileno_ = PyObject_AsFileDescriptor(ostream)
        if fileno_ == -1:
            raise TypeError("bad output stream")
        else:
            fileno_ = os.dup(fileno_)
            if fileno_ == -1:
                raise TypeError("bad output stream")
            else:
                fstream = stdio.fdopen(fileno_, "a+")
                if fstream is NULL:
                    errno.errno = 0
                    raise TypeError("invalid ostream")

    return fstream


cdef class _CLib:
    """Library object to handle C API initialization/finalization.

    .. warning:: this is meant for internal use only. **Do not use it**.
    """
    def __cinit__(self, *args, **kwargs):
        cdef bytes msg

        # @TODO: check
        # if EPR_C_API_VERSION != "2.2":
        #     raise ImportError(
        #         f"C library version not supported: {EPR_C_API_VERSION!r}")

        # if epr_init_api(e_log_warning, epr_log_message, NULL):
        if epr_init_api(e_log_warning, NULL, NULL):
            msg = <char*>epr_get_last_err_message()
            epr_clear_err()
            raise ImportError(
                f"unable to initialize EPR API library: "
                f"{_to_str(msg, 'ascii')}"
            )

    def __dealloc__(self):
        epr_close_api()

    def __init__(self):
        raise TypeError(
            f"{self.__class__.__name__!r} class cannot be instantiated from "
            f"Python"
        )


# global _CLib instance
cdef _CLib _EPR_C_LIB = None


cdef class EprObject:
    cdef object epr_c_lib

    def __cinit__(self, *args, **kargs):
        self.epr_c_lib = _EPR_C_LIB

    def __dealloc__(self):
        self.epr_c_lib = None

    def __init__(self):
        raise TypeError(
            f"{self.__class__.__name__!r} class cannot be instantiated from "
            f"Python"
        )


cpdef get_numpy_dtype(EPR_EDataTypeId type_id):
    """get_numpy_dtype(epr_type)

    Return the numpy datatype specified EPR type ID.
    """
    try:
        return _DTYPE_MAP[type_id]
    except KeyError:
        raise ValueError(f"invalid EPR type ID: {type_id}")


cpdef uint get_data_type_size(EPR_EDataTypeId type_id):
    """get_data_type_size(type_id)

    Gets the size in bytes for an element of the given data type.
    """
    return epr_get_data_type_size(type_id)


cpdef str data_type_id_to_str(EPR_EDataTypeId type_id):
    """data_type_id_to_str(type_id)

    Gets the "C" data type string for the given data type.
    """
    cdef char* type_id_str = <char*>epr_data_type_id_to_str(type_id)
    return _to_str(type_id_str, "ascii")


cpdef str get_scaling_method_name(EPR_ScalingMethod method):
    """get_scaling_method_name(method)

    Return the name of the specified scaling method.
    """
    try:
        return _METHOD_MAP[method]
    except KeyError:
        raise ValueError(f"invalid scaling method: {method!r}")


cpdef str get_sample_model_name(EPR_SampleModel model):
    """get_sample_model_name(model)

    Return the name of the specified sample model.
    """
    try:
        return _MODEL_MAP[model]
    except KeyError:
        raise ValueError(f"invalid sample model: {model!r}")


cdef class DSD(EprObject):
    """Dataset descriptor.

    The DSD class contains information about the properties of a
    dataset and its location within an ENVISAT product file.
    """
    cdef EPR_SDSD* _ptr
    cdef object _parent     # Dataset or Product

    cdef inline check_closed_product(self):
        if isinstance(self, Dataset):
            (<Dataset>self._parent).check_closed_product()
        else:
            # elif isinstance(self, Product):
            (<Product>self._parent).check_closed_product()

    @property
    def index(self):
        """The index of this DSD (zero-based)."""
        self.check_closed_product()
        return self._ptr.index

    @property
    def ds_name(self):
        """The dataset name."""
        self.check_closed_product()
        return _to_str(self._ptr.ds_name, "ascii")

    @property
    def ds_type(self):
        """The dataset type descriptor."""
        self.check_closed_product()
        return _to_str(self._ptr.ds_type, "ascii")

    @property
    def filename(self):
        """The filename in the DDDB with the description of this dataset."""
        self.check_closed_product()
        return _to_str(self._ptr.filename, "ascii")

    @property
    def ds_offset(self):
        """The offset of dataset-information the product file."""
        self.check_closed_product()
        return self._ptr.ds_offset

    @property
    def ds_size(self):
        """The size of dataset-information in dataset product file."""
        self.check_closed_product()
        return self._ptr.ds_size

    @property
    def num_dsr(self):
        """The number of dataset records for the given dataset name."""
        self.check_closed_product()
        return self._ptr.num_dsr

    @property
    def dsr_size(self):
        """The size of dataset record for the given dataset name."""
        self.check_closed_product()
        return self._ptr.dsr_size

    # --- high level interface ------------------------------------------------
    def __repr__(self):
        return f"epr.DSD({self.ds_name!r})"

    def __eq__(self, other):
        cdef EPR_SDSD* p1 = NULL
        cdef EPR_SDSD* p2 = NULL

        if isinstance(other, self.__class__):
            p1 = (<DSD>self)._ptr
            p2 = (<DSD>other)._ptr

            if p1 == p2:
                return True

            (<DSD>self).check_closed_product()

            return ((p1.index == p2.index) and
                    (p1.ds_offset == p2.ds_offset) and
                    (p1.ds_size == p2.ds_size) and
                    (p1.num_dsr == p2.num_dsr) and
                    (p1.dsr_size == p2.dsr_size)and
                    (cstring.strcmp(p1.ds_name, p2.ds_name) == 0) and
                    (cstring.strcmp(p1.ds_type, p2.ds_type) == 0) and
                    (cstring.strcmp(p1.filename, p2.filename) == 0))

        return NotImplemented

    # --- low level interface -------------------------------------------------
    @property
    def _magic(self):
        """The magic number for internal C structure."""
        self.check_closed_product()
        return self._ptr.magic


cdef new_dsd(EPR_SDSD* ptr, EprObject parent=None):
    if ptr is NULL:
        pyepr_null_ptr_error()

    cdef DSD instance = DSD.__new__(DSD)

    instance._ptr = ptr
    instance._parent = parent   # Dataset or Product

    return instance


cdef class Field(EprObject):
    """Represents a field within a record.

    A field is composed of one or more data elements of one of the
    types defined in the internal ``field_info`` structure.

    .. seealso:: :class:`Record`
    """
    cdef EPR_SField* _ptr
    cdef Record _parent

    cdef inline check_closed_product(self):
        self._parent.check_closed_product()

    cdef inline _check_write_mode(self):
        self._parent._check_write_mode()

    cdef long _get_offset(self, bint absolute=0) except -1:
        cdef bint found = 0
        cdef int i = 0
        cdef int num_fields_in_record = 0
        cdef long offset = 0
        cdef const char* name = NULL
        cdef const EPR_Field* field = NULL
        cdef const EPR_FieldInfo* info = NULL
        cdef const EPR_Record* record = NULL

        info = <EPR_FieldInfo*>self._ptr.info
        name = info.name
        record = self._parent._ptr
        num_fields_in_record = epr_get_num_fields(record)
        for i in range(num_fields_in_record):
            field = epr_get_field_at(record, i)
            info = <EPR_FieldInfo*>field.info
            if info.name == name:
                found = 1
                break
            offset += info.tot_size

        if not found:
            raise EPRError("unable to compute field offset")
        elif absolute:
            offset += self._parent._get_offset(absolute)

        return offset

    def print(self, ostream=None):
        """print(self, ostream=None)

        Write the field to specified file (default: :data:`sys.stdout`).

        This method writes formatted contents of the field to
        specified *ostream* text file or (default) the ASCII output
        is be printed to standard output (:data:`sys.stdout`).

        :param ostream:
            the (opened) output file object

        .. note:: the *ostream* parameter have to be a *real* file not
                  a generic stream object like
                  :class:`StringIO.StringIO` instances
        """
        cdef FILE* fstream = NULL

        self.check_closed_product()

        fstream = pyepr_get_file_stream(ostream)
        with nogil:
            epr_print_field(self._ptr, fstream)
            stdio.fflush(fstream)
            stdio.fclose(fstream)

        pyepr_check_errors()

    # def dump_field(self):
    #     epr_dump_field(self._ptr)
    #     pyepr_check_errors()

    def get_unit(self):
        """get_unit(self)

        Gets the unit of the field.
        """
        cdef const char* unit = NULL

        self.check_closed_product()

        unit = epr_get_field_unit(self._ptr)

        if unit is NULL:
            return ""
        else:
            return _to_str(<char*>unit, "ascii")

    def get_description(self):
        """get_description(self)

        Gets the description of the field.
        """
        cdef char* description = NULL
        self.check_closed_product()
        description = <char*>epr_get_field_description(self._ptr)
        return _to_str(description, "ascii")

    def get_num_elems(self):
        """get_num_elems(self)

        Gets the number of elements of the field.
        """
        self.check_closed_product()
        return epr_get_field_num_elems(self._ptr)

    def get_name(self):
        """get_name(self)

        Gets the name of the field.
        """
        cdef char* name = NULL
        self.check_closed_product()
        name = <char*>epr_get_field_name(self._ptr)
        return _to_str(name, "ascii")

    def get_type(self):
        """get_type(self)

        Gets the type of the field.
        """
        self.check_closed_product()
        return epr_get_field_type(self._ptr)

    def get_elem(self, uint index=0):
        """get_elem(self, index=0)

        Field single element access.

        This function is for getting the elements of a field.

        :param int index:
            the zero-based index of element to be returned, must not be
            negative
        :returns:
            the typed value from given field
        """
        cdef EPR_STime* eprtime

        self.check_closed_product()

        etype = epr_get_field_type(self._ptr)

        if etype == e_tid_uchar:
            val = epr_get_field_elem_as_uchar(self._ptr, index)
        elif etype == e_tid_char:
            val = epr_get_field_elem_as_char(self._ptr, index)
        elif etype == e_tid_ushort:
            val = epr_get_field_elem_as_ushort(self._ptr, index)
        elif etype == e_tid_short:
            val = epr_get_field_elem_as_short(self._ptr, index)
        elif etype == e_tid_uint:
            val = epr_get_field_elem_as_uint(self._ptr, index)
        elif etype == e_tid_int:
            val = epr_get_field_elem_as_int(self._ptr, index)
        elif etype == e_tid_float:
            val = epr_get_field_elem_as_float(self._ptr, index)
        elif etype == e_tid_double:
            val = epr_get_field_elem_as_double(self._ptr, index)
        elif etype == e_tid_string:
            if index != 0:
                raise ValueError(f"invalid index: {index}")
            val = <char*>epr_get_field_elem_as_str(self._ptr)
        # elif etype == e_tid_spare:
        #     val = epr_get_field_elem_as_str(self._ptr)
        elif etype == e_tid_time:
            if index != 0:
                raise ValueError(f"invalid index: {index}")

            # use casting to silence warnings
            eprtime = <EPR_STime*>epr_get_field_elem_as_mjd(self._ptr)
            val = EPRTime(eprtime.days, eprtime.seconds, eprtime.microseconds)
        else:
            raise ValueError("invalid field type")

        pyepr_check_errors()
        return val

    def get_elems(self):
        """get_elems(self)

        Field array element access.

        This function is for getting an array of field elements of the
        field.

        :returns:
            the data array (:class:`numpy.ndarray`) having the type of
            the field
        """
        cdef void* buf = NULL
        cdef int ndim = 1
        cdef np.npy_intp[1] shape
        cdef np.ndarray out
        cdef EPR_Time* t = NULL
        cdef np.NPY_TYPES dtype

        self.check_closed_product()

        shape[0] = epr_get_field_num_elems(self._ptr)
        etype = epr_get_field_type(self._ptr)
        msg = f"Filed({self.get_name()!r}) elems pointer is null"

        if etype == e_tid_time:
            if shape[0] != 1:
                raise ValueError(
                    f"unexpected number of elements: {shape[0]}"
                )
            t = <EPR_Time*>epr_get_field_elem_as_mjd(self._ptr)
            if t is NULL:
                pyepr_null_ptr_error(msg)

            out = np.ndarray(1, MJD)
            out[0]["days"] = t.days
            out[0]["seconds"] = t.seconds
            out[0]["microseconds"] = t.microseconds

            return out

        if etype == e_tid_uchar:
            dtype = np.NPY_UBYTE
            buf = <uchar*>epr_get_field_elems_uchar(self._ptr)
            if buf is NULL:
                pyepr_null_ptr_error(msg)
        elif etype == e_tid_char:
            dtype = np.NPY_BYTE
            buf = <char*>epr_get_field_elems_char(self._ptr)
            if buf is NULL:
                pyepr_null_ptr_error(msg)
        elif etype == e_tid_ushort:
            dtype = np.NPY_USHORT
            buf = <ushort*>epr_get_field_elems_ushort(self._ptr)
            if buf is NULL:
                pyepr_null_ptr_error(msg)
        elif etype == e_tid_short:
            dtype = np.NPY_SHORT
            buf = <short*>epr_get_field_elems_short(self._ptr)
            if buf is NULL:
                pyepr_null_ptr_error(msg)
        elif etype == e_tid_uint:
            dtype = np.NPY_UINT
            buf = <uint*>epr_get_field_elems_uint(self._ptr)
            if buf is NULL:
                pyepr_null_ptr_error(msg)
        elif etype == e_tid_int:
            dtype = np.NPY_INT
            buf = <int*>epr_get_field_elems_int(self._ptr)
            if buf is NULL:
                pyepr_null_ptr_error(msg)
        elif etype == e_tid_float:
            dtype = np.NPY_FLOAT
            buf = <float*>epr_get_field_elems_float(self._ptr)
            if buf is NULL:
                pyepr_null_ptr_error(msg)
        elif etype == e_tid_double:
            dtype = np.NPY_DOUBLE
            buf = <double*>epr_get_field_elems_double(self._ptr)
            if buf is NULL:
                pyepr_null_ptr_error(msg)
        elif etype == e_tid_string:
            if shape[0] != 1:
                raise ValueError(
                    f"unexpected number of elements: {shape[0]} "
                    "for e_tid_string"
                )
            elem = self.get_elem()
            return np.asarray(elem)
            # ndim = 0
            # dtype = np.NPY_STRING
            # buf = <char*>epr_get_field_elem_as_str(self._ptr)
            # if buf is NULL:
            #     pyepr_null_ptr_error(msg)
        # elif etype == e_tid_unknown:
        #     pass
        # elif etype = e_tid_spare:
        #     pass
        else:
            raise ValueError(f"invalid field type: {etype}")

        out = np.PyArray_SimpleNewFromData(ndim, shape, dtype, <void*>buf)
        # np.PyArray_CLEARFLAG(out, NPY_ARRAY_WRITEABLE)  # new in numpy 1.7
        # Make the ndarray keep a reference to this object
        np.set_array_base(out, self)

        return out

    cdef _set_elems(self, np.ndarray elems, uint index=0):
        cdef Record record
        cdef Dataset dataset
        cdef Product product
        cdef FILE* istream
        cdef size_t ret
        cdef size_t nelems
        cdef size_t elemsize
        cdef size_t datasize
        cdef long file_offset
        cdef long field_offset
        cdef char* buf
        cdef EPR_DataTypeId etype = epr_get_field_type(self._ptr)
        cdef const void* p = NULL

        dtype = _DTYPE_MAP[etype]

        elems = np.ascontiguousarray(elems, dtype=dtype)

        record = self._parent
        dataset = record._parent
        product = dataset._parent
        istream = product._ptr.istream

        nelems = elems.size
        elemsize = epr_get_data_type_size(etype)
        datasize = elemsize * nelems
        field_offset = index * elemsize
        file_offset = self._get_offset(absolute=1)
        buf = <char*>self._ptr.elems + field_offset
        p = _to_ptr(elems, etype)

        with nogil:
            cstring.memcpy(<void*>buf, p, datasize)

        if SWAP_BYTES:
            elems = elems.byteswap()
            p = _to_ptr(elems, etype)

        with nogil:
            stdio.fseek(istream, file_offset + field_offset, stdio.SEEK_SET)
            ret = stdio.fwrite(p, elemsize, nelems, product._ptr.istream)
        if ret != nelems:
            raise IOError(f"write error: {ret} of {datasize} bytes written")

    def set_elem(self, elem, uint index=0):
        """set_elem(self, elem, index=0)

        Set Field array element.

        This function is for setting an array of field element of the
        field.

        :param elem:
            value of the element to set
        :param int index:
            the zero-based index of element to be set, must not be
            negative. Default: 0.
        """
        self.check_closed_product()
        self._check_write_mode()

        if self._parent.index is None:
            raise NotImplementedError(
                "setting elements is not implemented on MPH/SPH records"
            )

        elem = np.asarray(elem)
        if elem.size != 1:
            raise ValueError(
                f"invalid shape {elem.shape!r}, scalar value expected"
            )

        self._set_elems(elem, index)

    def set_elems(self, elems):
        """set_elems(self, elems)

        Set Field array elements.

        This function is for setting an array of field elements of the
        field.

        :param elems:
            np.ndarray of elements to set
        """
        cdef uint nelems

        self.check_closed_product()
        self._check_write_mode()

        if self._parent._index is None:
            raise NotImplementedError(
                "setting elements is not implemented on MPH/SPH records"
            )

        elems = np.ascontiguousarray(elems)
        nelems = epr_get_field_num_elems(self._ptr)
        if elems.ndim > 1 or elems.size != nelems:
            raise ValueError(
                f"invalid shape {elems.shape!r}, '({nelems},)' value expected"
            )

        self._set_elems(elems)

    @property
    def tot_size(self):
        """The total size in bytes of all data elements of a field.

        *tot_size* is a derived variable, it is computed at runtime and
        not stored in the DSD-DB.
        """
        cdef EPR_FieldInfo* info = <EPR_FieldInfo*>self._ptr.info
        return info.tot_size

    # --- high level interface ------------------------------------------------
    def __repr__(self):
        return (
            f"epr.Field({self.get_name()!r}) {self.get_num_elems()} "
            f"{data_type_id_to_str(self.get_type())} elements"
        )

    def __str__(self):
        cdef object name = self.get_name()
        cdef EPR_DataTypeId type_ = self.get_type()
        cdef int num_elems = 0

        if type_ == e_tid_string:
            return f"{name} = {self.get_elem().decode('UTF-8')!r}"
        elif type_ == e_tid_time:
            days, seconds, microseconds = self.get_elem()
            return f"{name} = {{d={days}, j={seconds}, m={microseconds}}}"
        else:
            num_elems = epr_get_field_num_elems(self._ptr)

            if type_ == e_tid_uchar:
                fmt = "%u"
            elif type_ == e_tid_char:
                fmt = "%d"
            elif type_ == e_tid_ushort:
                fmt = "%u"
            elif type_ == e_tid_short:
                fmt = "%d"
            elif type_ == e_tid_uint:
                fmt = "%u"
            elif type_ == e_tid_int:
                fmt = "%d"
            elif type_ == e_tid_float:
                fmt = "%f"
            elif type_ == e_tid_double:
                fmt = "%f"
            else:
                if num_elems > 1:
                    data = ["<<unknown data type>>"] * num_elems
                    data = ", ".join(data)
                    return f"{name} = {{{data}}}"
                else:
                    return f"{name} = <<unknown data type>>"

            if num_elems > 1:
                data = ", ".join([fmt % item for item in self.get_elems()])
                return f"{name} = {{{data}}}"
            else:
                return f"{name} = {fmt % self.get_elem()}"

    def __eq__(self, other):
        cdef size_t n = 0
        cdef EPR_SField* p1 = NULL
        cdef EPR_SField* p2 = NULL

        if isinstance(other, self.__class__):
            p1 = (<Field>self)._ptr
            p2 = (<Field>other)._ptr

            if p1 == p2:
                return True

            (<Field>self).check_closed_product()

            if ((epr_get_field_num_elems(p1) != epr_get_field_num_elems(p2)) or
                (epr_get_field_type(p1) != epr_get_field_type(p2)) or
                (cstring.strcmp(epr_get_field_unit(p1),
                                epr_get_field_unit(p2)) != 0) or
                (cstring.strcmp(epr_get_field_description(p1),
                                epr_get_field_description(p2)) != 0) or
                (cstring.strcmp(epr_get_field_name(p1),
                                epr_get_field_name(p2)) != 0)):

                return False

            n = epr_get_data_type_size(epr_get_field_type(p1))
            if n != 0:
                n *= epr_get_field_num_elems(p1)
            # pyepr_check_errors()
            if n <= 0:
                # @TODO: check
                return True

            return (cstring.memcmp(p1.elems, p2.elems, n) == 0)

        return NotImplemented

    def __len__(self):
        self.check_closed_product()

        if epr_get_field_type(self._ptr) == e_tid_string:
            return cstring.strlen(epr_get_field_elem_as_str(self._ptr))
        else:
            return epr_get_field_num_elems(self._ptr)

    # --- low level interface -------------------------------------------------
    @property
    def _magic(self):
        """The magic number for internal C structure."""
        self.check_closed_product()
        return self._ptr.magic

    def get_offset(self):
        """Field offset in bytes within the Record."""
        self.check_closed_product()
        return self._get_offset()


cdef new_field(EPR_SField* ptr, Record parent=None):
    if ptr is NULL:
        pyepr_null_ptr_error()

    cdef Field instance = Field.__new__(Field)

    instance._ptr = ptr
    instance._parent = parent

    return instance


cdef class Record(EprObject):
    """Represents a record read from an ENVISAT dataset.

    A record is composed of multiple fields.

    .. seealso:: :class:`Field`
    """
    cdef EPR_SRecord* _ptr
    cdef object _parent     # Dataset or Product
    cdef bint _dealloc
    cdef int _index

    def __dealloc__(self):
        if not self._dealloc:
            return

        if self._ptr is not NULL:
            epr_free_record(self._ptr)
            pyepr_check_errors()

    cdef inline check_closed_product(self):
        if isinstance(self._parent, Dataset):
            (<Dataset>self._parent).check_closed_product()
        else:
            # elif isinstance(self._parent, Product):
            (<Product>self._parent).check_closed_product()

    cdef inline _check_write_mode(self):
        if isinstance(self._parent, Dataset):
            (<Dataset>self._parent)._check_write_mode()
        else:
            # elif isinstance(self._parent, Product):
            (<Product>self._parent)._check_write_mode()

    cdef inline uint _get_offset(self, bint absolute=0):
        cdef EPR_RecordInfo* info = <EPR_RecordInfo*>self._ptr.info
        cdef uint offset = self._index * info.tot_size

        # assert self._index is not None

        if absolute:
            offset += (<Dataset>self._parent)._get_offset()

        return offset

    def get_num_fields(self):
        """get_num_fields(self)

        Gets the number of fields contained in the record.
        """
        return epr_get_num_fields(self._ptr)

    def print(self, ostream=None):
        """print(self, ostream=None)

        Write the record to specified file.

        This method writes formatted contents of the record to
        specified *ostream* text file or (default) the ASCII output
        is be printed to standard output (:data:`sys.stdout`).

        :param ostream:
            the (opened) output file object

        .. note:: the *ostream* parameter have to be a *real* file not
                  a generic stream object like
                  :class:`StringIO.StringIO` instances
        """
        cdef FILE* fstream = NULL

        self.check_closed_product()

        fstream = pyepr_get_file_stream(ostream)
        with nogil:
            epr_print_record(self._ptr, fstream)
            stdio.fflush(fstream)
            stdio.fclose(fstream)

        pyepr_check_errors()

    def print_element(self, uint field_index, uint element_index,
                      ostream=None):
        """print_element(self, field_index, element_index, ostream=None)

        Write the specified field element to file.

        This method writes formatted contents of the specified field
        element to the *ostream* text file or (default) the ASCII output
        will be printed to standard output (:data:`sys.stdout`).

        :param int field_index:
            the index of field in the record
        :param int element_index:
            the index of element in the specified field
        :param ostream:
            the (opened) output file object

        .. note:: the *ostream* parameter have to be a *real* file not
                  a generic stream object like
                  :class:`StringIO.StringIO` instances.
        """
        cdef FILE* fstream = NULL

        self.check_closed_product()

        fstream = pyepr_get_file_stream(ostream)
        with nogil:
            epr_print_element(self._ptr, field_index, element_index, fstream)
            stdio.fflush(fstream)
            stdio.fclose(fstream)

        pyepr_check_errors()

    def get_field(self, str name):
        """get_field(self, name)

        Gets a field specified by name.

        The field is here identified through the given name.
        It contains the field info and all corresponding values.

        :param str name:
            the the name of required field
        :returns:
            the specified :class:`Field` or raises an exception
            (:exc:`EPRValueError`) if an error occurred
        """
        cdef EPR_SField* field_ptr
        cdef bytes cname = _to_bytes(name)

        self.check_closed_product()

        field_ptr = <EPR_SField*>epr_get_field(self._ptr, cname)
        if field_ptr is NULL:
            pyepr_null_ptr_error(f"unable to get field {name!r}")

        return new_field(field_ptr, self)

    def get_field_at(self, uint index):
        """get_field_at(self, index)

        Gets a field at the specified position within the record.

        :param int index:
            the zero-based index (position within record) of the field
        :returns:
            the field or raises and exception (:exc:`EPRValueError`)
            if an error occurred
        """
        cdef EPR_SField* field_ptr

        self.check_closed_product()

        field_ptr = <EPR_SField*>epr_get_field_at(self._ptr, index)
        if field_ptr is NULL:
            pyepr_null_ptr_error(f"unable to get field at index {index}")

        return new_field(field_ptr, self)

    @property
    def dataset_name(self):
        """The name of the dataset to which this record belongs to."""
        self.check_closed_product()
        cdef EPR_RecordInfo* info = <EPR_RecordInfo*>self._ptr.info
        if info.dataset_name == NULL:
            return ""
        else:
            return _to_str(info.dataset_name)

    @property
    def tot_size(self):
        """The total size in bytes of the record.

        It includes all data elements of all fields of a record in a
        product file.

        *tot_size* is a derived variable, it is computed at runtime
        and not stored in the DSD-DB.
        """
        self.check_closed_product()
        cdef EPR_RecordInfo* info = <EPR_RecordInfo*>self._ptr.info
        return info.tot_size

    @property
    def index(self):
        """Index of the record within the dataset.

        It is *None* for empty records (created with
        :meth:`Dataset.create_record` but still not read) and for *MPH*
        (see :meth:`epr.Product.get_mph`) and *SPH* (see
        :meth:`epr.Product.get_sph`) records.

        .. seealso:: :meth:`epr.Dataset.read_record`
        """
        return self._index if self._index >= 0 else None

    # --- high level interface ------------------------------------------------
    def get_field_names(self):
        """get_field_names(self)

        Return the list of names of the fields in the product.

        .. note:: this method has no correspondent in the C API.
        """
        cdef EPR_SField* field_ptr
        cdef int idx
        cdef char* name
        cdef int num_fields

        self.check_closed_product()
        num_fields = epr_get_num_fields(self._ptr)

        names = []
        for idx in range(num_fields):
            field_ptr = <EPR_SField*>epr_get_field_at(self._ptr, idx)
            name = <char*>epr_get_field_name(field_ptr)
            names.append(_to_str(name, "ascii"))

        return names

    def fields(self):
        """fields(self)

        Return the list of fields contained in the record.
        """
        return list(self)

    def __iter__(self):
        self.check_closed_product()
        cdef int num_fields = epr_get_num_fields(self._ptr)
        cdef int idx
        for idx in range(num_fields):
            yield self.get_field_at(idx)

    def __str__(self):
        self.check_closed_product()
        return "\n".join(map(str, self))

    def __repr__(self):
        self.check_closed_product()
        return (
            f"{super(Record, self).__repr__()} {self.get_num_fields()} fields"
        )

    # --- low level interface -------------------------------------------------
    @property
    def _magic(self):
        """The magic number for internal C structure."""
        self.check_closed_product()
        return self._ptr.magic

    def get_offset(self):
        """Record offset in bytes within the Dataset."""
        if self._index >= 0:
            self.check_closed_product()
            return self._get_offset()
        else:
            return None


cdef new_record(EPR_SRecord* ptr, EprObject parent=None, bint dealloc=False):
    if ptr is NULL:
        pyepr_null_ptr_error()

    cdef Record instance = Record.__new__(Record)

    instance._ptr = ptr
    instance._parent = parent       # Dataset or Product
    instance._dealloc = dealloc
    instance._index = -1

    return instance


cdef class Raster(EprObject):
    """Represents a raster in which data will be stored.

    All "size" parameter are in PIXEL.
    """
    cdef EPR_SRaster* _ptr
    cdef Band _parent
    cdef object _data

    def __dealloc__(self):
        if self._ptr is not NULL:
            epr_free_raster(self._ptr)

    @property
    def data_type(self):
        """The data type of the band's pixels.

        All ``E_TID_*`` types are possible.
        """
        return self._ptr.data_type

    @property
    def source_width(self):
        """The width of the source."""
        return self._ptr.source_width

    @property
    def source_height(self):
        """The height of the source."""
        return self._ptr.source_height

    @property
    def source_step_x(self):
        """The sub-sampling for the across-track direction in pixel."""
        return self._ptr.source_step_x

    @property
    def source_step_y(self):
        """The sub-sampling for the along-track direction in pixel."""
        return self._ptr.source_step_y

    def get_width(self):
        """get_width(self)

        Gets the raster's width in pixels.
        """
        return epr_get_raster_width(self._ptr)

    def get_height(self):
        """get_height(self)

        Gets the raster's height in pixels.
        """
        return epr_get_raster_height(self._ptr)

    def get_elem_size(self):
        """get_elem_size(self)

        The size in byte of a single element (sample) of this
        raster's buffer.
        """
        return epr_get_raster_elem_size(self._ptr)

    def get_pixel(self, int x, int y):
        """get_pixel(x, y)

        Single pixel access.

        This function is for getting the values of the elements of a
        raster (i.e. pixel).

        :param int x:
            the (zero-based) X coordinate of the pixel
        :param int y:
            the (zero-based) Y coordinate of the pixel
        :returns:
            the typed value at the given coordinate
        """
        if (x < 0 or <uint>x >= self._ptr.raster_width or
                y < 0 or <uint>y >= self._ptr.raster_height):
            raise ValueError(f"index out of range: x={x}, y={y}")

        cdef EPR_EDataTypeId dtype = self._ptr.data_type

        if dtype == e_tid_uint:
            val = epr_get_pixel_as_uint(self._ptr, x, y)
        elif dtype == e_tid_int:
            val = epr_get_pixel_as_int(self._ptr, x, y)
        elif dtype == e_tid_float:
            val = epr_get_pixel_as_float(self._ptr, x, y)
        elif dtype == e_tid_double:
            val = epr_get_pixel_as_double(self._ptr, x, y)
        else:
            raise ValueError(
                f"invalid data type: {<char*>epr_data_type_id_to_str(dtype)!r}"
            )

        pyepr_check_errors()

        return val

    # --- high level interface ------------------------------------------------
    cdef np.ndarray toarray(self):
        cdef np.NPY_TYPES dtype = _epr_to_numpy_type_id(self._ptr.data_type)
        cdef np.npy_intp[2] shape
        cdef np.ndarray result

        if dtype == np.NPY_NOTYPE:
            raise TypeError("invalid data type")
        else:
            shape[0] = self._ptr.raster_height
            shape[1] = self._ptr.raster_width

            result = np.PyArray_SimpleNewFromData(2, shape, dtype,
                                                  self._ptr.buffer)

            # Make the ndarray keep a reference to this object
            np.set_array_base(result, self)

        return result

    @property
    def data(self):
        """Raster data exposed as :class:`numpy.ndarray` object.

        .. note:: this property shares the data buffer with the
                  :class:`Raster` object so any change in its contents
                  is also reflected to the :class:`Raster` object.
        """
        cdef object data

        if self._data is not None:
            data = self._data()
            if data is not None:
                return data

        if self._ptr.buffer is NULL:
            return np.ndarray(())

        data = self.toarray()
        self._data = PyWeakref_NewRef(data, None)

        return data

    def __repr__(self):
        return (
            f"{super(Raster, self).__repr__()} "
            f"{data_type_id_to_str(self.data_type)} "
            f"({self.get_height()}L x {self.get_width()}P)"
        )

    # --- low level interface -------------------------------------------------
    @property
    def _magic(self):
        """The magic number for internal C structure."""
        return self._ptr.magic


cdef new_raster(EPR_SRaster* ptr, Band parent=None):
    if ptr is NULL:
        pyepr_null_ptr_error()

    cdef Raster instance = Raster.__new__(Raster)

    instance._ptr = ptr
    instance._parent = parent       # Band or None
    instance._data = None

    return instance


def create_raster(EPR_EDataTypeId data_type, uint src_width, uint src_height,
                  uint xstep=1, uint ystep=1):
    """create_raster(data_type, src_width, src_height, xstep=1, ystep=1)

    Creates a raster of the specified data type.

    This function can be used to create any type of raster, e.g. for
    later use as a bit-mask.

    :param data_type:
        the type of the data to stored in the raster, must be one of
        E_TID_*
    :param int src_width:
        the width (across track dimension) of the source to be read
        into the raster.
        See description of :meth:`Band.create_compatible_raster`
    :param int src_height:
        the height (along track dimension) of the source to be read
        into the raster.
        See description of :meth:`Band.create_compatible_raster`
    :param int xstep:
        the sub-sampling step across track of the source when reading
        into the raster
    :param int ystep:
        the sub-sampling step along track of the source when reading
        into the raster
    :returns:
        the new :class:`Raster` instance

    .. seealso:: description of :meth:`Band.create_compatible_raster`
    """
    if xstep == 0 or ystep == 0:
        raise ValueError(f"invalid step: xspet={xstep}, ystep={ystep}")

    cdef EPR_SRaster* raster_ptr
    raster_ptr = epr_create_raster(data_type, src_width, src_height,
                                   xstep, ystep)
    if raster_ptr is NULL:
        pyepr_null_ptr_error("unable to create a new raster")

    return new_raster(raster_ptr)


def create_bitmask_raster(uint src_width, uint src_height,
                          uint xstep=1, uint ystep=1):
    """create_bitmask_raster(src_width, src_height, xstep=1, ystep=1)

    Creates a raster to be used for reading bitmasks.

    The raster returned always is of type ``byte``.

    :param int src_width:
        the width (across track dimension) of the source to be read
        into the raster
    :param int src_height:
        the height (along track dimension) of the source to be read
        into the raster
    :param int xstep:
        the sub-sampling step across track of the source when reading
        into the raster
    :param int ystep:
        the sub-sampling step along track of the source when reading
        into the raster
    :returns:
        the new raster instance or raises an exception
        (:exc:`EPRValueError`) if an error occurred

    .. seealso:: the description of
                 :meth:`Band.create_compatible_raster`
    """
    if xstep == 0 or ystep == 0:
        raise ValueError(f"invalid step: xspet={xstep}, ystep={ystep}")

    cdef EPR_SRaster* raster_ptr
    raster_ptr = epr_create_bitmask_raster(src_width, src_height, xstep, ystep)
    if raster_ptr is NULL:
        pyepr_null_ptr_error("unable to create a new raster")

    return new_raster(raster_ptr)


cdef class Band(EprObject):
    """The band of an ENVISAT product.

    The Band class contains information about a band within an ENVISAT
    product file which has been opened with the :func:`open` function.

    A new Band instance can be obtained with the
    :meth:`Product.get_band` method.
    """

    cdef EPR_SBandId* _ptr
    cdef Product _parent

    cdef inline int check_closed_product(self) except -1:
        if self._ptr is NULL:
            raise ValueError("I/O operation on closed file")

        elif self._parent.check_closed_product() == -1:
            self._ptr = NULL
            raise

        return 0

    @property
    def product(self):
        """The :class:`Product` instance to which this band belongs to."""
        return self._parent

    @property
    def spectr_band_index(self):
        """The (zero-based) spectral band index.

        -1 if this is not a spectral band.
        """
        self.check_closed_product()
        return self._ptr.spectr_band_index

    @property
    def sample_model(self):
        """The sample model operation.

        The sample model operation applied to the source dataset for
        getting the correct samples from the MDS (for example MERIS
        L2).

        Possible values are:

        * ``*``     --> no operation (direct copy)
        * ``1OF2``  --> first byte of 2-byte interleaved MDS
        * ``2OF2``  --> second byte of 2-byte interleaved MDS
        * ``0123``  --> combine 3-bytes interleaved to 4-byte integer

        """
        self.check_closed_product()
        return self._ptr.sample_model

    @property
    def data_type(self):
        """The data type of the band's pixels.

        Possible values are:

        * ``*``         --> the datatype remains unchanged.
        * ``uint8_t``   --> 8-bit unsigned integer
        * ``uint32_t``  --> 32-bit unsigned integer
        * ``Float``     --> 32-bit IEEE floating point

        """
        self.check_closed_product()
        return self._ptr.data_type

    @property
    def scaling_method(self):
        """Scaling method.

        The scaling method which must be applied to the raw source data
        in order to get the "real" pixel values in geo-physical units.

        Possible values are:

        * ``*``            --> no scaling applied
        * ``Linear_Scale`` --> linear scaling applied::

            y = offset + scale * x

        * ``Log_Scale``    --> logarithmic scaling applied::

            y = log10(offset + scale * x)

        """
        self.check_closed_product()
        return self._ptr.scaling_method

    @property
    def scaling_offset(self):
        """The scaling offset.

        Possible values are:

        * ``*`` --> no offset provided (implies scaling_method=*)
        * ``const`` --> a floating point constant
        * ``GADS.field[.field2]` --> value is provided in global
          annotation dataset with name ``GADS`` in field ``field``.
          Optionally a second element index for multiple-element fields
          can be given too

        """
        self.check_closed_product()
        return self._ptr.scaling_offset

    @property
    def scaling_factor(self):
        """The scaling factor.

        Possible values are:

        * ``*`` --> no factor provided (implies scaling_method=*)
        * ``const`` --> a floating point constant
        * ``GADS.field[.field2]`` --> value is provided in global
          annotation dataset with name `GADS` in field `field``.
          Optionally a second element index for multiple-element fields
          can be given too

        """
        self.check_closed_product()
        return self._ptr.scaling_factor

    @property
    def bm_expr(self):
        """A bit-mask expression used to filter valid pixels.

        All others are set to zero.
        """
        self.check_closed_product()
        if self._ptr.bm_expr is NULL:
            return None
        else:
            return _to_str(self._ptr.bm_expr, "ascii")

    @property
    def unit(self):
        """The geophysical unit for the band's pixel values."""
        self.check_closed_product()
        if self._ptr.unit is NULL:
            return None
        else:
            return _to_str(self._ptr.unit, "ascii")

    @property
    def description(self):
        """A short description of the band's contents."""
        self.check_closed_product()
        if self._ptr.description is NULL:
            return None
        else:
            return _to_str(self._ptr.description, "ascii")

    @property
    def lines_mirrored(self):
        """Mirrored lines flag.

        If true (=1) lines will be mirrored (flipped) after read into a
        raster in order to ensure a pixel ordering in raster X
        direction from WEST to EAST.
        """
        self.check_closed_product()
        return <bint>self._ptr.lines_mirrored

    @property
    def dataset(self):
        """The source dataset.

        The source dataset containing the raw data used to create the
        band's pixel values.
        """
        self.check_closed_product()
        cdef EPR_SDatasetId* dataset_id = self._ptr.dataset_ref.dataset_id
        cdef const char* cname = epr_get_dataset_name(dataset_id)
        cdef str name = _to_str(cname)
        return self.product.get_dataset(name)

    def get_name(self):
        """get_name(self)

        Gets the name of the band.
        """
        cdef char* name = NULL
        self.check_closed_product()
        name = <char*>epr_get_band_name(self._ptr)
        return _to_str(name, "ascii")

    def create_compatible_raster(self, uint src_width=0, uint src_height=0,
                                 uint xstep=1, uint ystep=1):
        """create_compatible_raster(self, src_width, src_height, xstep=1, ystep=1)

        Creates a raster which is compatible with the data type of
        the band.

        The created raster is used to read the data in it (see
        :meth:`Band.read_raster`).

        The raster is defined on the grid of the product, from which
        the data are read. Spatial subsets and under-sampling are
        possible) through the parameter of the method.

        A raster is an object that allows direct access to data of a
        certain portion of the ENVISAT product that are read into the
        it.
        Such a portion is called the source. The complete ENVISAT
        product can be much greater than the source.
        One can move the raster over the complete ENVISAT product and
        read in turn different parts (always of the size of the source)
        of it into the raster.
        The source is specified by the parameters *height* and *width*.

        A typical example is a processing in blocks. Lets say, a block
        has 64x32 pixel. Then, my source has a width of 64 pixel and a
        height of 32 pixel.

        Another example is a processing of complete image lines. Then,
        my source has a widths of the complete product (for example
        1121 for a MERIS RR product), and a height of 1).
        One can loop over all blocks read into the raster and process
        it.

        In addition, it is possible to defined a sub-sampling step for
        a raster. This means, that the source is not read 1:1 into the
        raster, but that only every 2nd or 3rd pixel is read. This step
        can be set differently for the across track (source_step_x) and
        along track (source_step_y) directions.

        :param int src_width:
            the width (across track dimension) of the source to be read
            into the raster (default: scene_width)
        :param int src_height:
            the height (along track dimension) of the source to be read
            into the raster (default: scene_height)
        :param int xstep:
            the sub-sampling step across track of the source when
            reading into the raster (default=1)
        :param int ystep:
            the sub-sampling step along track of the source when
            reading into the raster (default=1)
        :returns:
            the new raster instance or raises an exception
            (:exc:`EPRValueError`) if an error occurred

        .. note::

            src_width and src_height are the dimantion of the of the source
            area. If one specifies a *step* parameter the resulting raster
            will have a size that is smaller that the specifies source size::

                raster_size = src_size // step

        """
        cdef EPR_SRaster* raster_ptr = NULL
        cdef uint scene_width
        cdef uint scene_height

        self.check_closed_product()

        scene_width = epr_get_scene_width(self._parent._ptr)
        scene_height = epr_get_scene_height(self._parent._ptr)

        if src_width == 0:
            src_width = scene_width
        elif src_width > scene_width:
            raise ValueError(
                f"requested raster width ({src_width}) is too large for the "
                f"Band (scene_width={scene_width})"
            )

        if src_height == 0:
            src_height = scene_height
        elif src_height > scene_height:
            raise ValueError(
                f"requested raster height ({src_height}) is too large for the "
                f"Band (scene_height={scene_height})"
            )

        if xstep > src_width:
            raise ValueError(
                f"xstep ({xstep}) too large for the requested width "
                f"({src_width})"
            )

        if ystep > src_height:
            raise ValueError(
                f"ystep ({ystep}) too large for the requested height "
                f"({src_height})"
            )

        raster_ptr = epr_create_compatible_raster(self._ptr,
                                                  src_width, src_height,
                                                  xstep, ystep)
        if raster_ptr is NULL:
            pyepr_null_ptr_error(
                f"unable to create compatible raster "
                f"with width={src_width}, height={src_height}, "
                f"xstep={xstep}, ystep={ystep}"
            )

        return new_raster(raster_ptr, self)

    cpdef read_raster(self, int xoffset=0, int yoffset=0, Raster raster=None):
        """read_raster(self, xoffset=0, yoffset=0, Raster raster=None)

        Reads (geo-)physical values of the band of the specified
        source-region.

        The source-region is a defined part of the whole ENVISAT
        product image, which shall be read into a raster.
        In this routine the coordinates are specified, where the
        source-region to be read starts.
        The dimension of the region and the sub-sampling are attributes
        of the raster into which the data are read.

        :param int xoffset:
            across-track source coordinate in pixel coordinates
            (zero-based) of the upper right corner of the source-region
        :param int yoffset:
            along-track source coordinate in pixel coordinates
            (zero-based) of the upper right corner of the source-region
        :param epr.Raster raster:
            :class:`Raster` instance set with appropriate parameters to
            read into. If not provided a new :class:`Raster` is
            instantiated
        :returns:
            the :class:`Raster` instance in which data are read

        This method raises an instance of the appropriate
        :exc:`EPRError` sub-class if case of errors

        .. seealso:: :meth:`Band.create_compatible_raster` and
                     :func:`create_raster`
        """
        cdef int ret
        cdef uint scene_width
        cdef uint scene_height

        self.check_closed_product()

        if raster is None:
            raster = self.create_compatible_raster()

        scene_width = epr_get_scene_width(self._parent._ptr)
        scene_height = epr_get_scene_height(self._parent._ptr)

        if (xoffset + raster._ptr.source_width > scene_width or
                yoffset + raster._ptr.source_height > scene_height):
            raise ValueError(
                "at lease part of the requested area is outside the scene"
            )

        raster._data = None

        with nogil:
            ret = epr_read_band_raster(self._ptr, xoffset, yoffset,
                                       raster._ptr)

        if ret != 0:
            pyepr_check_errors()

        return raster

    # --- high level interface ------------------------------------------------
    def read_as_array(
        self,
        width=None,
        height=None,
        uint xoffset=0,
        uint yoffset=0,
        uint xstep=1,
        uint ystep=1,
    ):
        """read_as_array(
            width=None, height=None, xoffset=0, yoffset=0, xstep=1, ystep=1
        )

        Reads the specified source region as an :class:`numpy.ndarray`.

        The source-region is a defined part of the whole ENVISAT
        product image, which shall be read into a raster.
        In this routine the coordinates are specified, where the
        source-region to be read starts.
        The dimension of the region and the sub-sampling are attributes
        of the raster into which the data are read.

        :param int width:
            the width (across track dimension) of the source to be read
            into the raster. If not provided reads as much as possible
        :param int height:
            the height (along track dimension) of the source to be read
            into the raster. If not provided reads as much as possible
        :param int xoffset:
            across-track source coordinate in pixel coordinates
            (zero-based) of the upper right corner of the source-region
        :param int yoffset:
            along-track source coordinate in pixel coordinates
            (zero-based) of the upper right corner of the source-region
        :param int xstep:
            the sub-sampling step across track of the source when
            reading into the raster
        :param int ystep:
            the sub-sampling step along track of the source when
            reading into the raster
        :returns:
            the :class:`numpy.ndarray` instance in which data are read

        This method raises an instance of the appropriate
        :exc:`EPRError` sub-class if case of errors

        .. seealso:: :meth:`Band.create_compatible_raster`,
                     :func:`create_raster` and :meth:`Band.read_raster`
        """
        cdef uint w
        cdef uint h
        cdef EPR_ProductId* product_id

        self.check_closed_product()
        product_id = self._parent._ptr

        if width is None:
            w = epr_get_scene_width(product_id)
            if w > xoffset:
                width = w - xoffset
            else:
                raise ValueError("xoffset os larger that the scene width")

        if height is None:
            h = epr_get_scene_height(product_id)
            if h > yoffset:
                height = h - yoffset
            else:
                raise ValueError("yoffset os larger that the scene height")

        raster = self.create_compatible_raster(width, height, xstep, ystep)
        self.read_raster(xoffset, yoffset, raster)

        return raster.data

    def __repr__(self):
        return (
            f"epr.Band({self.get_name()!r}) of "
            f"epr.Product({self.product.id_string!r})"
        )

    # --- low level interface -------------------------------------------------
    @property
    def _magic(self):
        """The magic number for internal C structure."""
        self.check_closed_product()
        return self._ptr.magic

    @property
    def _field_index(self):
        """Index or the field (within the dataset) containing the raw
        data used to create the band's pixel values.

        It is set to -1 if not used.
        """
        self.check_closed_product()
        return self._ptr.dataset_ref.field_index

    @property
    def _elem_index(self):
        """Index or the element (within the dataset field) containing
        the raw data used to create the band's pixel values.

        It is set to -1 if not used.
        """
        self.check_closed_product()
        return self._ptr.dataset_ref.elem_index


cdef new_band(EPR_SBandId* ptr, Product parent=None):
    if ptr is NULL:
        pyepr_null_ptr_error()

    cdef Band instance = Band.__new__(Band)

    instance._ptr = ptr
    instance._parent = parent

    return instance


cdef class Dataset(EprObject):
    """ENVISAT dataset.

    The Dataset class contains information about a dataset within an
    ENVISAT product file which has been opened with the :func:`open`
    function.

    A new Dataset instance can be obtained with the
    :meth:`Product.get_dataset` or :meth:`Product.get_dataset_at`
    methods.
    """
    cdef EPR_SDatasetId* _ptr
    cdef Product _parent

    cdef inline check_closed_product(self):
        self._parent.check_closed_product()

    cdef inline _check_write_mode(self):
        self._parent._check_write_mode()

    cdef inline uint _get_offset(self):
        cdef const EPR_SDSD* dsd = epr_get_dsd(self._ptr)
        return dsd.ds_offset

    @property
    def product(self):
        """The :class:`Product` instance to which this dataset belongs to."""
        return self._parent

    @property
    def description(self):
        """A short description of the band's contents."""
        if self._ptr is not NULL:
            self.check_closed_product()
            if self._ptr.description is not NULL:
                return _to_str(self._ptr.description, "ascii")
        return ""

    def get_name(self):
        """get_name(self)

        Gets the name of the dataset.
        """
        cdef char* name

        if self._ptr is not NULL:
            self.check_closed_product()
            name = <char*>epr_get_dataset_name(self._ptr)
            return _to_str(name, "ascii")
        return ""

    def get_dsd_name(self):
        """get_dsd_name(self)

        Gets the name of the DSD (dataset descriptor).
        """
        cdef char* name

        if self._ptr is not NULL:
            self.check_closed_product()
            name = <char*>epr_get_dsd_name(self._ptr)
            return _to_str(name, "ascii")
        return ""

    def get_num_records(self):
        """get_num_records(self)

        Gets the number of records of the dataset.
        """
        if self._ptr is not NULL:
            self.check_closed_product()
            return epr_get_num_records(self._ptr)
        return 0

    def get_dsd(self):
        """get_dsd(self)

        Gets the dataset descriptor (DSD).
        """
        self.check_closed_product()
        return new_dsd(<EPR_SDSD*>epr_get_dsd(self._ptr), self)

    def create_record(self):
        """create_record(self)

        Creates a new record.

        Creates a new, empty record with a structure compatible with
        the dataset. Such a record is typically used in subsequent
        calls to :meth:`Dataset.read_record`.

        :returns:
            the new record instance
        """
        self.check_closed_product()
        return new_record(epr_create_record(self._ptr), self, True)

    def read_record(self, uint index=0, Record record=None):
        """read_record(self, index, record=None)

        Reads specified record of the dataset.

        The record is identified through the given zero-based record
        index. In order to reduce memory reallocation, a record
        (pre-)created by the method :meth:`Dataset.create_record` can
        be passed to this method.
        Data is then read into this given record.

        If no record (``None``) is given, the method initiates a new
        one.

        In both cases, the record in which the data is read into will
        be  returned.

        :param int index:
            the zero-based record index (default: 0)
        :param epr.Record record:
            a pre-created record to reduce memory reallocation, can be
            ``None`` (default) to let the function allocate a new
            record
        :returns:
            the record in which the data has been read into or raises
            an exception (:exc:`EPRValueError`) if an error occurred

        .. versionchanged:: 0.9

           The *index* parameter now defaults to zero

        """
        cdef EPR_SRecord* record_ptr = NULL

        self.check_closed_product()

        if record:
            record_ptr = (<Record>record)._ptr

        with nogil:
            record_ptr = epr_read_record(self._ptr, index, record_ptr)

        if record_ptr is NULL:
            pyepr_null_ptr_error(f"unable to read record at index {index}")

        if not record:
            record = new_record(record_ptr, self, True)

        record._index = index

        return record

    # --- high level interface ------------------------------------------------
    def records(self):
        """records(self)

        Return the list of records contained in the dataset.
        """
        return list(self)

    def __iter__(self):
        self.check_closed_product()
        cdef uint idx
        for idx in range(epr_get_num_records(self._ptr)):
            yield self.read_record(idx)

    def __str__(self):
        lines = [repr(self), ""]
        lines.extend(map(str, self))
        return "\n".join(lines)

    def __repr__(self):
        return (
            f"epr.Dataset({self.get_name()!r}) {self.get_num_records()} "
            f"records"
        )

    # --- low level interface -------------------------------------------------
    @property
    def _magic(self):
        """The magic number for internal C structure."""
        self.check_closed_product()
        return self._ptr.magic


cdef new_dataset(EPR_SDatasetId* ptr, Product parent=None):
    if ptr is NULL:
        pyepr_null_ptr_error()

    cdef Dataset instance = Dataset.__new__(Dataset)

    instance._ptr = ptr
    instance._parent = parent

    return instance


cdef class Product(EprObject):
    """ENVISAT product.

    The Product class provides methods and properties to get
    information about an ENVISAT product file.

    .. seealso:: :func:`open`
    """
    cdef EPR_SProductId* _ptr
    cdef str _mode

    def __cinit__(self, filename, str mode="rb"):
        pfilename = os.fspath(filename)
        cdef bytes bfilename
        cdef char* cfilename

        if hasattr(pfilename, "encode"):
            bfilename = _to_bytes(pfilename, _DEFAULT_FS_ENCODING)
            cfilename = bfilename
        else:
            cfilename = pfilename

        cdef bytes bmode
        cdef char* cmode

        if mode not in ("rb", "rb+", "r+b"):
            raise ValueError(f"invalid open mode: {mode!r}")

        self._mode = mode

        with nogil:
            self._ptr = epr_open_product(cfilename)

        if self._ptr is NULL:
            # try to get error info from the lib
            pyepr_check_errors()

            raise ValueError(f"unable to open '{filename}'")

        if "+" in mode:
            # reopen in "rb+" mode

            bmode = _to_bytes(mode)
            cmode = bmode

            with nogil:
                self._ptr.istream = stdio.freopen(cfilename, cmode,
                                                  self._ptr.istream)
            if self._ptr.istream is NULL:
                errno.errno = 0
                raise ValueError(
                    f"unable to open file '{filename}' in {mode!r} mode"
                )

    def __dealloc__(self):
        if self._ptr is not NULL:
            if "+" in self._mode:
                stdio.fflush(self._ptr.istream)
            epr_close_product(self._ptr)
            pyepr_check_errors()
            self._ptr = NULL

    cdef inline int check_closed_product(self) except -1:
        if self._ptr is NULL:
            raise ValueError("I/O operation on closed file")
        return 0

    cdef inline _check_write_mode(self):
        if "+" not in self._mode:
            raise TypeError("write operation on read-only file")

    def __init__(self, filename, mode="rb"):
        # @NOTE: this method suppresses the default behavior of EprObject
        #        that is raising an exception when it is instantiated by
        #        the user.
        pass

    def close(self):
        """close(self)

        Closes the ENVISAT :class:`epr.Product` product.

        Closes the :class:`epr.Product` product and free the underlying
        file descriptor.

        This method has no effect if the :class:`Product` is already
        closed. Once the :class:`Product` is closed, any operation on
        it will raise a ValueError.

        As a convenience, it is allowed to call this method more than
        once; only the first call, however, will have an effect.
        """
        if self._ptr is not NULL:
            # if "+" in self.mode:
            #     stdio.fflush(self._ptr.istream)
            epr_close_product(self._ptr)
            pyepr_check_errors()
            self._ptr = NULL

    def flush(self):
        """Flush the file stream."""
        cdef int ret
        if "+" in self.mode:
            ret = stdio.fflush(self._ptr.istream)
            if ret != 0:
                errno.errno = 0
                raise IOError("flush error")

    @property
    def file_path(self):
        """The file's path including the file name."""
        self.check_closed_product()
        if self._ptr.file_path is NULL:
            return None
        else:
            return _to_str(self._ptr.file_path, "ascii")

    @property
    def _fileno(self):
        """The fileno of the :class:`epr.Product` input stream.

        To be used with care.

        .. important::

            on MacOS-X the position of the file descriptor shall be
            reset to the original one after its use.
        """
        if self._ptr.istream is NULL:
            return None
        else:
            return fileno(self._ptr.istream)

    @property
    def mode(self):
        """String that specifies the mode in which the file is opened.

        Possible values: "rb" for read-only mode, "rb+" for read-write
        mode.
        """
        return self._mode

    @property
    def tot_size(self):
        """The total size in bytes of the product file."""
        self.check_closed_product()
        return self._ptr.tot_size

    @property
    def id_string(self):
        """The product identifier string obtained from the MPH
        parameter "PRODUCT".

        The first 10 characters of this string identify the product
        type, e.g. "MER_1P__FR" for a MERIS Level 1b full resolution
        product.
        The rest of the string decodes product instance properties.
        """
        self.check_closed_product()
        return _to_str(self._ptr.id_string, "ascii")

    @property
    def meris_iodd_version(self):
        """For MERIS L1b and RR and FR to provide backward compatibility."""
        self.check_closed_product()
        return self._ptr.meris_iodd_version

    def get_scene_width(self):
        """get_scene_width(self)

        Gets the product's scene width in pixels.
        """
        self.check_closed_product()
        return epr_get_scene_width(self._ptr)

    def get_scene_height(self):
        """get_scene_height(self)

        Gets the product's scene height in pixels.
        """
        self.check_closed_product()
        return epr_get_scene_height(self._ptr)

    def get_num_datasets(self):
        """get_num_datasets(self)

        Gets the number of all datasets contained in a product.
        """
        self.check_closed_product()
        return epr_get_num_datasets(self._ptr)

    def get_num_dsds(self):
        """get_num_dsds(self)

        Gets the number of all :class:`DSD`s.

        Gets the number of all :class:`DSD`s (dataset descriptors)
        contained in the product.
        """
        self.check_closed_product()
        return epr_get_num_dsds(self._ptr)

    def get_num_bands(self):
        """get_num_bands(self)

        Gets the number of all bands contained in a product.
        """
        self.check_closed_product()
        return epr_get_num_bands(self._ptr)

    def get_dataset_at(self, uint index):
        """get_dataset_at(self, index)

        Gets the dataset at the specified position within the product.

        :param int index:
            the index identifying the position of the dataset, starting
            with 0, must not be negative
        :returns:
            the requested :class:`Dataset`
        """
        cdef EPR_SDatasetId* dataset_id
        dataset_id = epr_get_dataset_id_at(self._ptr, index)
        if dataset_id is NULL:
            pyepr_null_ptr_error(f"unable to get dataset at index {index}")

        return new_dataset(dataset_id, self)

    def get_dataset(self, str name):
        """get_dataset(self, name)

        Gets the dataset corresponding to the specified dataset name.

        :param str name:
            the dataset name
        :returns:
            the requested :class:`Dataset` instance
        """
        cdef EPR_SDatasetId* dataset_id
        cdef bytes cname = _to_bytes(name)
        dataset_id = epr_get_dataset_id(self._ptr, cname)
        if dataset_id is NULL:
            pyepr_null_ptr_error(f"unable to get dataset {name!r}")

        return new_dataset(dataset_id, self)

    def get_dsd_at(self, uint index):
        """get_dsd_at(self, index)

        Gets the :class:`DSD` at the specified position.

        Gets the :class:`DSD` (dataset descriptor) at the specified
        position within the product.

        :param int index:
            the index identifying the position of the :class:`DSD`,
            starting with 0, must not be negative
        :returns:
            the requested :class:`DSD` instance
        """
        cdef EPR_SDSD* dsd_ptr

        self.check_closed_product()

        dsd_ptr = epr_get_dsd_at(self._ptr, index)
        if dsd_ptr is NULL:
            pyepr_null_ptr_error(f"unable to get DSD at index {index}")

        return new_dsd(dsd_ptr, self)

    def get_mph(self):
        """get_mph(self)

        The main product header (MPH) :class:`Record`.
        """
        cdef EPR_SRecord* record_ptr
        record_ptr = epr_get_mph(self._ptr)
        if record_ptr is NULL:
            pyepr_null_ptr_error("unable to get MPH record")

        return new_record(record_ptr, self, False)

    def get_sph(self):
        """get_sph(self)

        The specific product header (SPH) :class:`Record`.
        """
        cdef EPR_SRecord* record_ptr
        record_ptr = epr_get_sph(self._ptr)
        if record_ptr is NULL:
            pyepr_null_ptr_error("unable to get SPH record")

        return new_record(record_ptr, self, False)

    def get_band(self, str name):
        """get_band(self, name)

        Gets the band corresponding to the specified name.

        :param str name:
            the name of the band
        :returns:
            the requested :class:`Band` instance, or raises a
            :exc:`EPRValueError` if not found
        """
        cdef EPR_SBandId* band_id
        cdef bytes cname = _to_bytes(name)
        band_id = epr_get_band_id(self._ptr, cname)
        if band_id is NULL:
            pyepr_null_ptr_error(f"unable to get band {name!r}")

        return new_band(band_id, self)

    def get_band_at(self, uint index):
        """get_band_at(self, index)

        Gets the band at the specified position within the product.

        :param int index:
            the index identifying the position of the band, starting
            with 0, must not be negative
        :returns:
            the requested :class:`Band` instance, or raises a
            :exc:`EPRValueError` if not found
        """
        cdef EPR_SBandId* band_id
        band_id = epr_get_band_id_at(self._ptr, index)
        if band_id is NULL:
            pyepr_null_ptr_error(f"unable to get band at index {index}")

        return new_band(band_id, self)

    def read_bitmask_raster(self, str bm_expr, int xoffset, int yoffset,
                            Raster raster not None):
        """read_bitmask_raster(self, bm_expr, xoffset, yoffset, raster)

        Calculates a bit-mask raster.

        Calculates a bit-mask, composed of flags of the given product
        and combined as described in the given bit-mask expression, for
        the a certain dimension and sub-sampling as defined in the
        given raster.

        :param str bm_expr:
            a string holding the logical expression for the definition
            of the bit-mask. In a bit-mask expression, any number of
            the flag-names (found in the DDDB) can be composed with
            "(", ")", "NOT", "AND", "OR". Valid bit-mask expression are
            for example ``flags.LAND OR flags.CLOUD`` or
            ``NOT flags.WATER AND flags.TURBID_S``
       :param int xoffset:
            across-track coordinate in pixel coordinates (zero-based)
            of the upper right corner of the source-region
       :param int yoffset:
            along-track coordinate in pixel coordinates (zero-based)
            of the upper right corner of the source-region
       :param epr.Raster raster:
            the raster for the bit-mask. The data type of the raster
            must be either e_tid_uchar or e_tid_char
        :returns:
            zero for success, an error code otherwise

        .. seealso:: :func:`epr.create_bitmask_raster`
        """
        cdef bytes c_bm_expr = _to_bytes(bm_expr)
        cdef int ret = 0

        self.check_closed_product()

        ret = epr_read_bitmask_raster(self._ptr, c_bm_expr,
                                      xoffset, yoffset,
                                      (<Raster>raster)._ptr)
        if ret != 0:
            pyepr_check_errors()

        return raster

    # --- high level interface ------------------------------------------------
    @property
    def closed(self):
        """True if the :class:`epr.Product` is closed."""
        return self._ptr is NULL

    def get_dataset_names(self):
        """get_dataset_names(self)

        Return the list of names of the datasets in the product.

        .. note:: this method has no correspondent in the C API
        """
        cdef EPR_SDatasetId* dataset_ptr
        cdef int idx
        cdef char* name
        cdef int num_datasets

        self.check_closed_product()

        num_datasets = epr_get_num_datasets(self._ptr)

        names = []
        for idx in range(num_datasets):
            dataset_ptr = epr_get_dataset_id_at(self._ptr, idx)
            name = <char*>epr_get_dataset_name(dataset_ptr)
            names.append(_to_str(name, "ascii"))

        return names

    def get_band_names(self):
        """get_band_names(self)

        Return the list of names of the bands in the product.

        .. note:: this method has no correspondent in the C API
        """
        cdef EPR_SBandId* band_ptr
        cdef int idx
        cdef char* name
        cdef int num_bands

        self.check_closed_product()

        num_bands = epr_get_num_bands(self._ptr)

        names = []
        for idx in range(num_bands):
            band_ptr = epr_get_band_id_at(self._ptr, idx)
            name = <char*>epr_get_band_name(band_ptr)
            names.append(_to_str(name, "ascii"))

        return names

    def datasets(self):
        """datasets(self)

        Return the list of dataset in the product.
        """
        self.check_closed_product()
        cdef int num_datasets = epr_get_num_datasets(self._ptr)
        return [self.get_dataset_at(idx) for idx in range(num_datasets)]

    def bands(self):
        """bands(self)

        Return the list of bands in the product.
        """
        cdef int num_bands

        self.check_closed_product()

        num_bands = epr_get_num_bands(self._ptr)

        return [self.get_band_at(idx) for idx in range(num_bands)]

    def get_complex_band_as_array(
        self, str iname, str qname, *, bint strict=True
    ):
        """get_complex_band_as_array(self, iname, qname, *, strict=True)

        Return a complex array that is the combination of two bands.

        Return a complex array reading the real part from the band named
        "iname" and the imaginary part from the band named "qname".

        :param str iname:
            name of the band containing the real part of the complex array
        :param str qname:
            name of the band containing the imaginary part of the complex array
        :param bool strict:
            raise a `ValueError` if the and names provided in input (`iname`
            and `qname`) do not belong to the same dataset, or if
            `imane` / `qname` does not correspond to the real/imaginary
            components (respectively) of the dataset
        """
        re = self.get_band(iname)
        im = self.get_band(qname)
        if strict:
            if re.dataset.get_name() != im.dataset.get_name():
                raise ValueError(
                    "the input bands does not belong to the same dataset"
                )
            if not iname.startswith("i"):
                raise ValueError(
                    f"'iname' ('{iname}') does not correspond to the "
                    "real component of a complex band"
                )
            if not qname.startswith("q"):
                raise ValueError(
                    f"'qname' ('{qname}') does not correspond to the "
                    "imaginary component of a complex band"
                )
        return re.read_as_array() + 1j * im.read_as_array()

    # @TODO: iter on both datasets and bands (??)
    # def __iter__(self):
    #     return itertools.chain((self.datasets(), self.bands()))

    def __repr__(self):
        return (
            f"epr.Product({self.id_string!r}) {self.get_num_datasets()} "
            f"datasets, {self.get_num_bands()} bands"
        )

    def __str__(self):
        lines = [repr(self), ""]
        lines.extend(map(repr, self.datasets()))
        lines.append("")
        lines.extend(map(repr, self.bands()))
        return "\n".join(lines)

    def __enter__(self):
        return self

    def __exit__(self, *exc_info):
        self.close()

    # --- low level interface -------------------------------------------------
    @property
    def _magic(self):
        """The magic number for internal C structure."""
        self.check_closed_product()
        return self._ptr.magic


def open(filename, str mode="rb"):
    """open(filename)

    Open the ENVISAT product.

    Opens the ENVISAT product file with the given file path, reads MPH,
    SPH and all DSDs, organized the table with parameter of line length
    and tie points number.

    :param PathLike product_file_path:
        the path to the ENVISAT product file
    :param str mode:
        string that specifies the mode in which the file is opened.
        Allowed values: "rb", "rb+" for read-write mode.
        Default: mode="rb".
    :returns:
        the :class:`Product` instance representing the specified
        product. An exception (:exc:`exceptions.ValueError`) is raised
        if the file could not be opened.

    .. seealso :class:`Product`
    """
    return Product(filename, mode)


# library initialization/finalization
_EPR_C_LIB = _CLib.__new__(_CLib)


@atexit.register
def _close_api():
    # ensure that all EprObject(s) are collected before removing the last
    # reference to _EPR_C_LIB
    import gc
    gc.collect()

    global _EPR_C_LIB
    _EPR_C_LIB = None


# clean namespace
del atexit, namedtuple
